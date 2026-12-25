package com.brewlog.app.data

import com.brewlog.app.domain.AppData
import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.Brew
import com.brewlog.app.domain.Equipment
import com.brewlog.app.domain.EquipmentType
import com.brewlog.app.domain.Extraction
import com.brewlog.app.domain.GrinderSpec
import com.brewlog.app.domain.InputLimits
import com.brewlog.app.domain.MachineSample
import com.brewlog.app.domain.RecipeFile
import com.brewlog.app.domain.StarScore
import com.brewlog.app.domain.TasteAspect
import com.brewlog.app.domain.TasteFeedback
import com.brewlog.app.domain.WaterChemistry
import com.brewlog.app.domain.WeightSample
import com.brewlog.app.domain.clamped
import com.brewlog.app.domain.decodeLeniently
import com.brewlog.app.domain.sanitized
import kotlinx.serialization.descriptors.elementNames
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonObject
import java.time.Instant

/**
 * The wrapped BrewCurve backup shared by iOS, Android and web (docs/data-formats.md, "BrewCurve backup"):
 * `{ app, format, exportedAt, data, samples, machine }`. Port of BrewCurveBackup.swift.
 */
data class BrewCurveBackup(
    val data: AppData,
    val samples: Map<String, List<WeightSample>> = emptyMap(),
    val machine: Map<String, List<MachineSample>> = emptyMap(),
    /** Bean photos (JPEG or PNG) by bean id. */
    val photos: Map<String, ByteArray> = emptyMap(),
) {
    companion object {
        /** Samples per brew: 30 min at 10 Hz, like the live recorder. */
        val MAX_SAMPLES = (InputLimits.MAX_BREW_SECONDS * 10).toInt() + 10

        private val json = Json { ignoreUnknownKeys = true; isLenient = true; coerceInputValues = true }
        private val pretty = Json { prettyPrint = true; ignoreUnknownKeys = true; encodeDefaults = true }
        private val compact = Json { explicitNulls = false }

        const val MAX_PHOTO_BYTES = 2_000_000
        private const val MAX_BEANS = 1_000
        private const val MAX_EQUIPMENT = 1_000
        private const val MAX_BREWS = 10_000
        private const val MAX_RECIPES = 500
        /** 2100-01-01, later dates are clamped. */
        private const val MAX_DATE = 4_102_444_800_000

        private val gearTypes = EquipmentType.serializer().descriptor.elementNames.toSet()
        private val tasteAspects = TasteAspect.entries.map { it.key }.toSet()

        /** A JPEG or PNG of at most 2 MB (anything else in `photos` is ignored). */
        fun isPhoto(bytes: ByteArray): Boolean {
            if (bytes.size <= 8 || bytes.size > MAX_PHOTO_BYTES) return false
            val jpeg = bytes[0] == 0xFF.toByte() && bytes[1] == 0xD8.toByte() && bytes[2] == 0xFF.toByte()
            val png = bytes[0] == 0x89.toByte() && bytes[1] == 0x50.toByte() && bytes[2] == 0x4E.toByte() && bytes[3] == 0x47.toByte()
            return jpeg || png
        }

        fun isWrapped(element: JsonObject): Boolean =
            (element["app"] as? JsonPrimitive)?.content == "BrewLog" && element["data"] is JsonObject

        fun parse(element: JsonObject): BrewCurveBackup {
            val data = readData(element["data"] as JsonObject)
            val samples = (element["samples"] as? JsonObject)?.mapNotNull { (id, value) ->
                parseWeights(value)?.let { id to it }
            }?.toMap().orEmpty()
            val machine = (element["machine"] as? JsonObject)?.mapNotNull { (id, value) ->
                parseMachine(value)?.let { id to it }
            }?.toMap().orEmpty()
            val photos = (element["photos"] as? JsonObject)?.mapNotNull { (id, value) ->
                val text = (value as? JsonPrimitive)?.takeIf { it.isString }?.content ?: return@mapNotNull null
                if (id.length > 120 || text.length > MAX_PHOTO_BYTES * 4 / 3 + 8) return@mapNotNull null
                val bytes = runCatching { java.util.Base64.getMimeDecoder().decode(text) }.getOrNull() ?: return@mapNotNull null
                if (isPhoto(bytes)) id to bytes else null
            }?.toMap().orEmpty()
            return BrewCurveBackup(data, samples, machine, photos)
        }

        /** The `data` object. The file is untrusted: values are cleaned and clamped, a broken entry only drops itself. */
        fun readData(data: JsonObject): AppData = AppData(
            beans = entries(data["beans"], MAX_BEANS, ::bean).distinctBy { it.id },
            equipment = entries(data["equipment"], MAX_EQUIPMENT, ::gear).distinctBy { it.id },
            brews = entries(data["brews"], MAX_BREWS, ::brew).distinctBy { it.id },
            customRecipes = entries(data["customRecipes"], MAX_RECIPES) { RecipeFile.recipe(it)?.copy(isCustom = true) }.distinctBy { it.id },
        )

        private fun <T : Any> entries(list: JsonElement?, max: Int, read: (JsonObject) -> T?): List<T> =
            (list as? JsonArray)?.asSequence()?.mapNotNull { (it as? JsonObject)?.let(read) }?.take(max)?.toList().orEmpty()

        private fun bean(entry: JsonObject): Bean? {
            val bean = json.decodeLeniently(Bean.serializer(), JsonObject(entry.withUsableId())) ?: return null
            val now = System.currentTimeMillis()
            return bean.copy(
                name = bean.name.sanitized(InputLimits.MAX_NAME_LENGTH).ifEmpty { return null },
                roaster = bean.roaster.sanitized(InputLimits.MAX_NAME_LENGTH),
                origin = bean.origin.sanitized(InputLimits.MAX_NAME_LENGTH),
                varietal = bean.varietal.sanitized(InputLimits.MAX_NAME_LENGTH),
                roastDate = bean.roastDate?.coerceIn(0, now),
                tastingNotes = bean.tastingNotes.sanitized(InputLimits.MAX_LONG_TEXT),
                notes = bean.notes.sanitized(InputLimits.MAX_LONG_TEXT),
                bagWeight = bean.bagWeight.clamped(0.0, InputLimits.MAX_BAG_WEIGHT),
                remaining = bean.remaining.clamped(0.0, InputLimits.MAX_BAG_WEIGHT),
                price = bean.price?.clamped(0.0, InputLimits.MAX_PRICE)?.takeIf { it > 0 },
                frozenAt = bean.frozenAt?.coerceIn(0, now),
                externalId = externalId(bean.externalId),
                createdAt = bean.createdAt.coerceIn(0, MAX_DATE),
            )
        }

        private fun gear(entry: JsonObject): Equipment? {
            val known = (entry["type"] as? JsonPrimitive)?.content in gearTypes
            // Web backups up to 3.7 had the minerals in an object of their own.
            val water = entry["waterProfile"] as? JsonObject
            val fields = entry.withUsableId() + listOfNotNull(
                ("type" to JsonPrimitive("brewer")).takeIf { !known },
                water?.get("hardness")?.takeIf { entry["waterHardness"].number() == null }?.let { "waterHardness" to it },
                water?.get("alkalinity")?.takeIf { entry["waterAlkalinity"].number() == null }?.let { "waterAlkalinity" to it },
            )
            val gear = json.decodeLeniently(Equipment.serializer(), JsonObject(fields)) ?: return null
            return gear.copy(
                name = gear.name.sanitized(InputLimits.MAX_NAME_LENGTH).ifEmpty { return null },
                notes = gear.notes.sanitized(InputLimits.MAX_LONG_TEXT),
                waterHardness = gear.waterHardness?.clamped(0.0, WaterChemistry.MAX_PPM),
                waterAlkalinity = gear.waterAlkalinity?.clamped(0.0, WaterChemistry.MAX_PPM),
                grinder = gear.grinder.cleaned(),
                externalId = externalId(gear.externalId),
                createdAt = gear.createdAt.coerceIn(0, MAX_DATE),
            )
        }

        private fun brew(entry: JsonObject): Brew? {
            // These are read by hand: one unknown value in them must not cost the others.
            val fields = entry.withUsableId() - setOf("recipe", "feedback", "tasteScores")
            // Web backups up to 3.7 called the drink weight differently.
            val drink = entry["drinkWeight"]?.takeIf { entry["beverageWeight"].number() == null }
            val brew = json.decodeLeniently(Brew.serializer(), JsonObject(if (drink != null) fields + ("beverageWeight" to drink) else fields)) ?: return null
            val feedback = (entry["feedback"] as? JsonArray).orEmpty().mapNotNull {
                runCatching { json.decodeFromJsonElement(TasteFeedback.serializer(), it) }.getOrNull()
            }
            val scores = (entry["tasteScores"] as? JsonObject).orEmpty().mapNotNull { (key, value) ->
                value.number()?.takeIf { key in tasteAspects && it in 1.0..5.0 }?.let { key to StarScore.snapped(it) }
            }
            return brew.copy(
                recipe = entry["recipe"]?.let(RecipeFile::recipe),
                feedback = feedback.toSet(),
                tasteScores = scores.toMap(),
                date = brew.date.coerceIn(0, MAX_DATE),
                recipeId = brew.recipeId.sanitized(120),
                recipeName = brew.recipeName.sanitized(InputLimits.MAX_NAME_LENGTH).ifEmpty { "Brew" },
                dose = brew.dose.clamped(0.0, InputLimits.MAX_DOSE),
                targetWater = brew.targetWater.clamped(0.0, InputLimits.MAX_WATER),
                finalWeight = brew.finalWeight.clamped(0.0, InputLimits.MAX_WATER * 2),
                totalTime = brew.totalTime.clamped(0.0, InputLimits.MAX_BREW_SECONDS),
                waterTemp = brew.waterTemp.clamped(0.0, 100.0),
                grindSetting = brew.grindSetting.sanitized(InputLimits.MAX_SHORT_TEXT),
                grindValue = brew.grindValue?.clamped(0.0, 10_000.0),
                suggestedGrind = brew.suggestedGrind?.clamped(0.0, 10_000.0),
                brewerName = brew.brewerName.sanitized(InputLimits.MAX_NAME_LENGTH),
                grinderName = brew.grinderName.sanitized(InputLimits.MAX_NAME_LENGTH),
                grinderSpec = brew.grinderSpec?.cleaned(),
                filterName = brew.filterName.sanitized(InputLimits.MAX_NAME_LENGTH),
                tds = brew.tds?.clamped(0.0, Extraction.MAX_TDS)?.takeIf { it > 0 },
                beverageWeight = brew.beverageWeight?.clamped(0.0, InputLimits.MAX_WATER * 2)?.takeIf { it > 0 },
                milkWeight = brew.milkWeight?.clamped(0.0, InputLimits.MAX_WATER)?.takeIf { it > 0 },
                waterName = brew.waterName.sanitized(InputLimits.MAX_NAME_LENGTH),
                rating = brew.rating.coerceIn(0, 5),
                stars = brew.stars?.let(StarScore::snapped)?.takeIf { it > 0 },
                notes = brew.notes.sanitized(InputLimits.MAX_LONG_TEXT),
                externalId = externalId(brew.externalId),
            )
        }

        private fun GrinderSpec.cleaned(): GrinderSpec {
            val cleanStep = step.clamped(0.01, 100.0)
            return copy(
                step = cleanStep, adjustStep = adjustStep.clamped(cleanStep, 100.0),
                rangeNote = rangeNote.sanitized(InputLimits.MAX_SHORT_TEXT),
                defaultGrind = defaultGrind?.clamped(0.0, 10_000.0),
                micronsPerStep = micronsPerStep?.takeIf { it > 0 }?.clamped(0.01, 1_000.0),
            )
        }

        /** Without an id that can't be used as one: the entry gets a new one. */
        private fun JsonObject.withUsableId(): Map<String, JsonElement> {
            val id = (get("id") as? JsonPrimitive)?.takeIf { it.isString }?.content
            return if (id.isNullOrEmpty() || id.length > 120) this - "id" else this
        }

        private fun externalId(value: String?): String? = value?.sanitized(200)?.ifEmpty { null }

        /** `[[seconds, grams], …]`, `{t, w}` objects are read too. Out-of-range points are dropped. */
        fun parseWeights(value: JsonElement): List<WeightSample>? {
            val array = value as? JsonArray ?: return null
            return array.asSequence().mapNotNull { point ->
                val (t, w) = when (point) {
                    is JsonArray -> point.getOrNull(0).number() to point.getOrNull(1).number()
                    is JsonObject -> point["t"].number() to point["w"].number()
                    else -> null to null
                }
                if (t == null || w == null || t < 0 || t > InputLimits.MAX_BREW_SECONDS || w < -100 || w > InputLimits.MAX_WATER * 2) null
                else WeightSample(t, w)
            }.take(MAX_SAMPLES).toList()
        }

        /** `[{t, p, c, f}, …]`: seconds, bar, °C, ml/s. */
        fun parseMachine(value: JsonElement): List<MachineSample>? {
            val array = value as? JsonArray ?: return null
            return array.asSequence().mapNotNull { point ->
                val o = point as? JsonObject ?: return@mapNotNull null
                val t = o["t"].number() ?: return@mapNotNull null
                val p = o["p"].number() ?: return@mapNotNull null
                if (t < 0 || t > InputLimits.MAX_BREW_SECONDS || p < 0 || p > 20) return@mapNotNull null
                MachineSample(t, p, o["c"].number()?.takeIf { it in 0.0..150.0 }, o["f"].number()?.takeIf { it in 0.0..20.0 })
            }.take(MAX_SAMPLES).toList()
        }

        private fun JsonElement?.number(): Double? = (this as? JsonPrimitive)?.doubleOrNull?.takeIf { it.isFinite() }

        /** Pretty-printed, so a backup in Git shows readable diffs. */
        fun encode(backup: BrewCurveBackup, exportedAt: Instant = Instant.now()): String {
            val root = buildJsonObject {
                put("app", "BrewLog")
                put("format", 1)
                put("exportedAt", exportedAt.toString())
                put("data", pretty.encodeToJsonElement(AppData.serializer(), backup.data))
                putJsonObject("samples") {
                    for ((id, points) in backup.samples) if (points.isNotEmpty()) {
                        put(id, buildJsonArray { points.forEach { add(buildJsonArray { add(JsonPrimitive(it.t)); add(JsonPrimitive(it.w)) }) } })
                    }
                }
                if (backup.photos.isNotEmpty()) putJsonObject("photos") {
                    for ((id, bytes) in backup.photos) if (isPhoto(bytes)) put(id, java.util.Base64.getEncoder().encodeToString(bytes))
                }
                putJsonObject("machine") {
                    for ((id, points) in backup.machine) if (points.isNotEmpty()) {
                        put(id, compact.encodeToJsonElement(kotlinx.serialization.builtins.ListSerializer(MachineSample.serializer()), points))
                    }
                }
            }
            return pretty.encodeToString(JsonElement.serializer(), root)
        }
    }
}

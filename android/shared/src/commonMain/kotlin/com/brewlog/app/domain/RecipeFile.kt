package com.brewlog.app.domain

import kotlinx.serialization.DeserializationStrategy
import kotlinx.serialization.descriptors.elementNames
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull

/**
 * Reading and writing recipe files.
 * Matches iOS RecipeFile.swift: decodes single recipe, list of recipes, or { "recipes": [...] }.
 */
object RecipeFile {
    private val json = Json {
        ignoreUnknownKeys = true
        isLenient = true
        coerceInputValues = true
        prettyPrint = true
        // iOS and web fill in their own defaults for what is missing, so everything is written.
        encodeDefaults = true
        explicitNulls = false
    }

    private val stepKinds = StepKind.serializer().descriptor.elementNames.toSet()

    @Throws(Exception::class)
    fun decode(bytes: ByteArray): List<Recipe> = decode(bytes.decodeToString())

    /** A recipe this version can't read (e.g. a step kind from a newer one) is skipped, the others stay. */
    @Throws(Exception::class)
    fun decode(text: String): List<Recipe> {
        val trimmed = text.trim()
        if (trimmed.isEmpty()) throw IllegalArgumentException(tr("Recipe file is empty."))

        val element = try {
            json.parseToJsonElement(trimmed)
        } catch (e: Exception) {
            throw IllegalArgumentException(tr("No recipes found. A recipe file needs valid JSON with at least \"name\" and \"steps\"."), e)
        }
        val entries = when (element) {
            is JsonArray -> element
            is JsonObject -> if ("recipes" in element) element["recipes"] as? JsonArray ?: emptyList() else listOf(element)
            else -> emptyList()
        }
        val parsed = entries.asSequence().mapNotNull(::recipe).take(200).toList()
        if (parsed.isEmpty()) {
            throw IllegalArgumentException(tr("No recipes found. A recipe file needs valid JSON with at least \"name\" and \"steps\"."))
        }
        return parsed
    }

    /** One recipe, or null. Only `name` and `steps` are required, the defaults are the ones in docs/data-formats.md. */
    fun recipe(element: JsonElement): Recipe? {
        val fields = (element as? JsonObject)?.filterValues { it !is JsonNull } ?: return null
        val steps = (fields["steps"] as? JsonArray)?.map { it as? JsonObject ?: return null } ?: return null
        if ((fields["name"] as? JsonPrimitive)?.isString != true) return null
        if (steps.any { step -> step["kind"]?.let { (it as? JsonPrimitive)?.content !in stepKinds } == true }) return null
        fun numbers(vararg keys: String) = steps.mapNotNull { step -> keys.firstNotNullOfOrNull { (step[it] as? JsonPrimitive)?.doubleOrNull } }
        val defaults = mapOf(
            "id" to JsonPrimitive("custom-" + newId()),
            "temperature" to JsonPrimitive(94.0),
            "water" to JsonPrimitive(numbers("target", "water").maxOrNull()?.takeIf { it > 0 } ?: 250.0),
            "targetTime" to JsonPrimitive((numbers("time").maxOrNull() ?: 0.0) + 60),
            "flowMin" to JsonPrimitive(3.0),
            "flowMax" to JsonPrimitive(8.0),
        )
        return json.decodeLeniently(Recipe.serializer(), JsonObject(defaults + fields), keep = setOf("steps"))?.validated()
    }

    fun encode(recipes: List<Recipe>): String {
        return if (recipes.size == 1) {
            json.encodeToString(Recipe.serializer(), recipes[0])
        } else {
            json.encodeToString(kotlinx.serialization.builtins.ListSerializer(Recipe.serializer()), recipes)
        }
    }

    const val EXAMPLE_FILE_NAME = "example-recipe-template.json"

    val EXAMPLE_RECIPE_JSON: String = """
{
  "id": "template-custom-v60",
  "name": "My Custom Pour-Over",
  "author": "Home Barista",
  "method": "v60",
  "summary": "Crisp, sweet, and balanced cup with floral aroma and vibrant citrus acidity.",
  "tasteNotes": "Bergamot, jasmine blossoms, honey sweetness and juicy peach.",
  "taste": {
    "acidity": 4,
    "sweetness": 4,
    "body": 3,
    "clarity": 5
  },
  "dose": 15.0,
  "water": 250.0,
  "temperature": 93.0,
  "grind": "Medium-fine (approx. 600–750 µm)",
  "targetTime": 180.0,
  "flowMin": 3.0,
  "flowMax": 6.0,
  "steps": [
    {
      "kind": "bloom",
      "time": 0.0,
      "target": 50.0,
      "note": "Pour evenly and gently swirl to saturate all grounds."
    },
    {
      "kind": "pour",
      "time": 45.0,
      "target": 150.0,
      "note": "Pour in concentric circles from center out."
    },
    {
      "kind": "pour",
      "time": 90.0,
      "target": 250.0,
      "note": "Final gentle pour to target weight; gentle swirl at the end."
    },
    {
      "kind": "remove",
      "time": 180.0,
      "note": "Drawdown finished. Remove dripper and enjoy!"
    }
  ],
  "tips": [
    "Rinse paper filter before adding coffee to wash out paper taste and pre-heat dripper.",
    "Keep kettle spout close to the slurry to minimize turbulent splashing."
  ]
}
""".trimIndent()

    fun fileName(recipes: List<Recipe>): String {
        val base = if (recipes.size == 1) recipes[0].name else "BrewCurve recipes"
        val cleaned = base.filter { it.isLetterOrDigit() || it in " -_" }.trim()
        return (if (cleaned.isEmpty()) "Recipe" else cleaned) + ".json"
    }
}

/**
 * Reads what can be read: a field of the wrong type or from a newer version gets its default instead of failing everything.
 * Null when a required field, or one of [keep], is broken.
 */
fun <T> Json.decodeLeniently(type: DeserializationStrategy<T>, fields: JsonObject, keep: Set<String> = emptySet()): T? {
    fun read(some: Map<String, JsonElement>): T? = try { decodeFromJsonElement(type, JsonObject(some)) } catch (_: Exception) { null }
    read(fields)?.let { return it }
    val needed = fields.filterKeys { key ->
        val index = type.descriptor.getElementIndex(key)
        key in keep || (index >= 0 && !type.descriptor.isElementOptional(index))
    }
    return read(needed + fields.filter { (key, value) -> key !in needed && read(needed + (key to value)) != null })
}

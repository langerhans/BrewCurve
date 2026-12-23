package com.brewlog.app.domain

import kotlinx.serialization.EncodeDefault
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.Transient
import kotlin.math.abs
import kotlin.math.max

// Port of BrewCurve/Models/Models.swift (value types + persisted records).

@Serializable
enum class RoastLevel(val displayName: String) {
    @SerialName("light") LIGHT("Light"),
    @SerialName("mediumLight") MEDIUM_LIGHT("Medium-light"),
    @SerialName("medium") MEDIUM("Medium"),
    @SerialName("mediumDark") MEDIUM_DARK("Medium-dark"),
    @SerialName("dark") DARK("Dark");

    /** 0 = lightest, 4 = darkest */
    val index: Int get() = ordinal
}

@Serializable
enum class ProcessMethod(val displayName: String) {
    @SerialName("washed") WASHED("Washed"),
    @SerialName("natural") NATURAL("Natural"),
    @SerialName("honey") HONEY("Honey"),
    @SerialName("anaerobic") ANAEROBIC("Anaerobic"),
    @SerialName("other") OTHER("Other"),
}

@Serializable
enum class EquipmentType(val displayName: String) {
    @SerialName("brewer") BREWER("Brewers"),
    @SerialName("grinder") GRINDER("Grinders"),
    @SerialName("kettle") KETTLE("Kettles"),
    @SerialName("filter") FILTER("Filters"),
    @SerialName("scale") SCALE("Scales"),
    @SerialName("water") WATER("Water"),
}

/** How fast water passes through a filter paper. This has a big effect on drawdown time. */
@Serializable
enum class FilterFlow(val displayName: String) {
    @SerialName("fast") FAST("Fast"),
    @SerialName("medium") MEDIUM("Medium"),
    @SerialName("slow") SLOW("Slow"),
}

enum class PaperShape { CONE, FLAT, CHEMEX }

/** How a grinder's setting is expressed. */
@Serializable
enum class GrindUnit(val displayName: String, internal val word: String) {
    @SerialName("clicks") CLICKS("Clicks", "clicks"),
    @SerialName("numbers") NUMBERS("Numbers", ""),
    @SerialName("dial") DIAL("Dial", ""),
    @SerialName("microns") MICRONS("Microns", "µm");

    val suffix: String get() = tr(word)
}

/** A grinder's adjustment scale, so suggestions can be concrete ("try 22 clicks"). */
@Serializable
data class GrinderSpec(
    val unit: GrindUnit = GrindUnit.CLICKS,
    /** Smallest increment, e.g. 1 click or 0.1 on a dial. */
    val step: Double = 1.0,
    /** What a sensible small adjustment is for this grinder. */
    val adjustStep: Double = 2.0,
    /** Most grinders get finer as the number goes down. */
    val finerIsLower: Boolean = true,
    /** Typical pour-over range, e.g. "20–30 clicks" (informational). */
    val rangeNote: String = "",
    /** Sensible starting default for pour-over / filter brew. */
    val defaultGrind: Double? = null,
    /** µm one smallest step moves the burrs, for the grind converter (optional). */
    val micronsPerStep: Double? = null,
) {
    private val decimals: Int get() = if (step < 1) (if (step < 0.1) 2 else 1) else 0

    fun format(value: Double): String {
        val number = num(fmtDecimals(value, decimals))
        return if (unit.suffix.isEmpty()) number else "$number ${unit.suffix}"
    }

    /** "7.5" or "24 clicks" in every language: for the question to Claude, which is in English. */
    fun plain(value: Double): String = "${fmtDecimals(value, decimals)} ${unit.word}".trim()

    fun formatDelta(delta: Double): String {
        val number = num(fmtDecimals(abs(delta), decimals))
        return when (unit) {
            GrindUnit.CLICKS -> tr(if (abs(delta) == 1.0) "{n} click" else "{n} clicks", "n" to number)
            GrindUnit.MICRONS -> "$number µm"
            GrindUnit.NUMBERS, GrindUnit.DIAL -> number
        }
    }

    /** Moves [value] by adjustment steps toward finer or coarser, snapped to [step]. */
    fun adjusted(value: Double, coarser: Boolean, multiplier: Double = 1.0): Double {
        val delta = adjustStep * multiplier
        val signed = if (coarser == finerIsLower) delta else -delta
        val snapped = roundHalfAway((value + signed) / step) * step
        return max(0.0, snapped)
    }

    /** Default starting grind for this grinder (explicit default, parsed range midpoint, or unit fallback). */
    fun defaultStartingValue(): Double {
        if (defaultGrind != null) return defaultGrind
        val match = Regex("(\\d+(?:\\.\\d+)?)[–-](\\d+(?:\\.\\d+)?)").find(rangeNote)
        if (match != null) {
            val low = match.groupValues[1].toDoubleOrNull()
            val high = match.groupValues[2].toDoubleOrNull()
            if (low != null && high != null && high >= low) {
                val mid = (low + high) / 2.0
                return roundHalfAway(mid / step) * step
            }
        }
        return when (unit) {
            GrindUnit.CLICKS -> 20.0
            GrindUnit.NUMBERS -> if (step < 1.0) 6.0 else 15.0
            GrindUnit.DIAL -> if (step < 1.0) 5.0 else 5.0
            GrindUnit.MICRONS -> 600.0
        }
    }
}

@Serializable
data class WeightSample(
    /** Seconds since brew start. */
    val t: Double,
    /** Grams on the scale. */
    val w: Double,
)

/**
 * Espresso: one reading from the machine (GaggiMate) or the pressure sensor during a shot.
 * Same JSON as iOS and web: {"t": seconds, "p": bar, "c": °C, "f": ml/s}. Stored per brew next to the weight curve.
 */
@Serializable
data class MachineSample(
    val t: Double,
    val p: Double,
    val c: Double? = null,
    val f: Double? = null,
)

@Serializable
data class PressureSample(
    /** Seconds since brew/shot start. */
    val t: Double,
    /** Extraction pressure in bar. */
    val bar: Double,
)

@Serializable
enum class TasteFeedback(val title: String, val subtitle: String) {
    @SerialName("perfect") PERFECT("Got the best out of it", "Nothing left to change: these settings become your reference"),
    @SerialName("sour") SOUR("Too sour", "Sharp, salty, thin, short finish"),
    @SerialName("bitter") BITTER("Too bitter", "Harsh, burnt, lingering bitterness"),
    @SerialName("weak") WEAK("Too weak", "Watery, lacking flavour"),
    @SerialName("strong") STRONG("Too strong", "Heavy, intense, muddy"),
    @SerialName("astringent") ASTRINGENT("Dry / astringent", "Drying, rough, mouth-puckering"),
    @SerialName("flat") FLAT("Flat / dull", "Lifeless, hollow, no sparkle"),
}

/** What can be scored one by one, by how strongly it came through (1–5). */
enum class TasteAspect(val key: String, val title: String) {
    AROMA("aroma", "Aroma"),
    SWEETNESS("sweetness", "Sweetness"),
    ACIDITY("acidity", "Acidity"),
    BODY("body", "Body"),
    AFTERTASTE("aftertaste", "Aftertaste"),
}

/** How good the coffee itself is. A well brewed cup can still be nothing special. */
@Serializable
enum class BeanVerdict(val title: String) {
    @SerialName("standout") STANDOUT("Standout"),
    @SerialName("solid") SOLID("Solid"),
    @SerialName("ordinary") ORDINARY("Nothing special"),
}

@Serializable
enum class BuyAgain(val title: String) {
    @SerialName("yes") YES("Buy again"),
    @SerialName("maybe") MAYBE("Maybe"),
    @SerialName("no") NO("Not again"),
}

/**
 * Ratings in tenths of a star (a tap gives halves, sliding the rest). Whole stars stay in [Brew.rating] (rounded down), so brews rated before half stars existed, older
 * app versions and backups keep working; the exact value is kept in [Brew.stars]. Same rules as `StarScore` on iOS.
 */
object StarScore {
    fun snapped(value: Double): Double =
        if (value > 0) (kotlin.math.floor(value * 10 + 0.5) / 10).coerceIn(0.5, 5.0) else 0.0

    /** Whole stars for an exact rating: 4.5 → 4, and 0.5 → 1 so it still counts as rated. */
    fun whole(stars: Double): Int = if (stars > 0) stars.toInt().coerceIn(1, 5) else 0

    /** The exact rating. Whole stars win when both don't belong together. */
    fun score(rating: Int, stars: Double?): Double =
        if (stars != null && stars > 0 && stars <= 5 && whole(stars) == rating) stars else rating.toDouble()

    /** "4" or "4.5". */
    fun text(score: Double): String = if (score == kotlin.math.floor(score)) score.toInt().toString() else fmt1(score)

    fun word(score: Double): String = when {
        score < 0.5 -> "Tap or slide to rate"
        score < 1.5 -> "Not for me"
        score < 2.5 -> "Below average"
        score < 3.5 -> "Decent"
        score < 4.5 -> "Good"
        score < 5 -> "Great"
        else -> "Outstanding"
    }
}

@OptIn(ExperimentalSerializationApi::class)
@Serializable
data class Bean(
    val id: String = newId(),
    val name: String = "",
    val roaster: String = "",
    val origin: String = "",
    val varietal: String = "",
    val process: ProcessMethod = ProcessMethod.WASHED,
    val roastLevel: RoastLevel = RoastLevel.LIGHT,
    /** Epoch millis. */
    val roastDate: Long? = null,
    val tastingNotes: String = "",
    val notes: String = "",
    val bagWeight: Double = 250.0,
    val remaining: Double = 250.0,
    val isArchived: Boolean = false,
    /** In the freezer since then: the roast date no longer counts. */
    val frozenAt: Long? = null,
    /** What you think of the coffee itself, whatever single cups were like; null = not said. */
    val verdict: BeanVerdict? = null,
    val buyAgain: BuyAgain? = null,
    val externalId: String? = null,
    @EncodeDefault val createdAt: Long = currentTimeMillis(),
) {
    val displayName: String get() = if (roaster.isEmpty()) name else "$name · $roaster"

    val isFrozen: Boolean get() = frozenAt != null

    /** Null without a roast date, and once the beans are in the freezer: they hardly age there. */
    fun daysOffRoast(now: Long = currentTimeMillis()): Int? =
        roastDate?.takeIf { frozenAt == null || now < frozenAt }?.let { ((now - it) / 86_400_000L).toInt() }

    /** "Frozen", "Ready in 9 days" or "16 d off roast"; null without a roast date. */
    val ageText: String? get() = if (isFrozen) "Frozen" else daysOffRoast()?.let(BeanAge::text)
}

@OptIn(ExperimentalSerializationApi::class)
@Serializable
data class Equipment(
    val id: String = newId(),
    val name: String,
    val type: EquipmentType,
    val notes: String = "",
    /** Brewers only. */
    val method: BrewMethod? = null,
    /** Filters only: flow speed of the paper. */
    val filterFlow: FilterFlow? = null,
    /** Filters only: roast level the paper is designed for (e.g. CAFEC roast-specific papers). */
    val idealRoast: RoastLevel? = null,
    /** Water profiles only: hardness (GH) and alkalinity (KH) in mg/L as CaCO3. */
    val waterHardness: Double? = null,
    val waterAlkalinity: Double? = null,
    /** Grinders only: adjustment scale. */
    val grinder: GrinderSpec = GrinderSpec(),
    val externalId: String? = null,
    @EncodeDefault val createdAt: Long = currentTimeMillis(),
) {
    val subtitle: String
        get() = when (type) {
            EquipmentType.FILTER -> listOfNotNull(
                filterFlow?.let { "${it.displayName} flow" },
                idealRoast?.let { "for ${it.displayName.lowercase()} roasts" },
            ).joinToString(" · ")
            EquipmentType.GRINDER -> "Adjust in steps of ${grinder.formatDelta(grinder.adjustStep)}" +
                if (grinder.rangeNote.isEmpty()) "" else " · pour-over ${grinder.rangeNote}"
            EquipmentType.BREWER -> method?.displayName ?: ""
            else -> notes
        }
}

@OptIn(ExperimentalSerializationApi::class)
@Serializable
data class Brew(
    val id: String = newId(),
    /** Always written: left out as a default (saved in the millisecond it was made), it would be read back as "now". */
    @EncodeDefault val date: Long = currentTimeMillis(),
    val recipeId: String = "",
    val recipeName: String = "",
    /** Snapshot of the (scaled) recipe used. */
    val recipe: Recipe? = null,
    val dose: Double = 0.0,
    val targetWater: Double = 0.0,
    val finalWeight: Double = 0.0,
    val totalTime: Double = 0.0,
    val waterTemp: Double = 0.0,
    /** Free-text grind (used when no grinder is selected). */
    val grindSetting: String = "",
    /** Numeric grind on the selected grinder's scale. */
    val grindValue: Double? = null,
    /** Grind suggested by the analysis after reviewing. Pre-filled next time. */
    val suggestedGrind: Double? = null,
    val brewerId: String? = null,
    val brewerName: String = "",
    val grinderId: String? = null,
    val grinderName: String = "",
    /** Snapshot of the grinder scale, so formatting and analysis survive deleting the grinder. */
    val grinderSpec: GrinderSpec? = null,
    val filterId: String? = null,
    val filterName: String = "",
    val filterFlow: FilterFlow? = null,
    val filterIdealRoast: RoastLevel? = null,
    val beanId: String? = null,
    val usedScale: Boolean = false,
    /** Refractometer reading in % (0–25), optional. */
    val tds: Double? = null,
    /** Weighed drink in grams, optional (estimated from the water otherwise). */
    val beverageWeight: Double? = null,
    /** Hario Switch: the coffee was poured back into the brewer and drawn through the bed a second time. */
    val recirculated: Boolean = false,
    /** Water profile used (gear of type water). */
    val waterId: String? = null,
    val waterName: String = "",
    /** Whole stars, 0 = not rated. Set together with [stars] through [withScore]. */
    val rating: Int = 0,
    /** The exact rating (0.5–5, in tenths); null for brews rated before half stars existed. */
    val stars: Double? = null,
    /** How strong each [TasteAspect] came through (1–5, in tenths), by its key. */
    val tasteScores: Map<String, Double> = emptyMap(),
    val feedback: Set<TasteFeedback> = emptySet(),
    val notes: String = "",
    val externalId: String? = null,
    /** Weight curve. Stored in a separate file per brew (see BrewRepository), not in the main data file. */
    @Transient val samples: List<WeightSample> = emptyList(),
    /** Pressure curve in bar (if pressure monitor was connected). */
    @Transient val pressureSamples: List<PressureSample> = emptyList(),
) {
    val ratio: Double get() = if (dose > 0) finalWeight / dose else 0.0
    val isReviewed: Boolean get() = rating > 0 || feedback.isNotEmpty() || tasteScores.isNotEmpty()

    /** The exact rating, 0 = not rated. */
    val score: Double get() = StarScore.score(rating, stars)

    fun withScore(value: Double): Brew {
        val snapped = StarScore.snapped(value)
        return copy(rating = StarScore.whole(snapped), stars = snapped.takeIf { it > 0 })
    }

    /** Human readable grind, e.g. "24 clicks" or the free text. */
    val grindDisplay: String
        get() = grindValue?.let { (grinderSpec ?: GrinderSpec()).format(it) } ?: grindSetting

    val isEspresso: Boolean
        get() = recipe?.method?.isEspresso == true

    val effectiveBeverageWeight: Double
        get() = beverageWeight ?: Extraction.estimatedBeverage(finalWeight, dose, isEspresso)

    val extractionYield: Double?
        get() = tds?.let { Extraction.yield(it, effectiveBeverageWeight, dose) }
}

/** Everything the app stores (except weight curves, which live in one file per brew). */
@Serializable
data class AppData(
    val version: Int = 1,
    val beans: List<Bean> = emptyList(),
    val equipment: List<Equipment> = emptyList(),
    val brews: List<Brew> = emptyList(),
    val customRecipes: List<Recipe> = emptyList(),
    /** "Recently deleted", newest first ([Trash]). Not part of backups. */
    val deletedBrews: List<DeletedBrew> = emptyList(),
)

enum class PingLeadMode(val raw: String, val title: String) {
    AUTO("auto", "Automatic (flow based)"),
    FIXED("fixed", "Fixed grams"),
}

enum class DarkMode(val raw: String, val title: String) {
    SYSTEM("system", "System"),
    LIGHT("light", "Light"),
    DARK("dark", "Dark"),
}

/** The app's accent color (Settings → Appearance), as sRGB hex for light and dark mode, plus the matching color for flow rates (the second data color next to
 * the accent). Same colors as on iOS. */
enum class AccentChoice(val raw: String, val title: String, val light: Long, val dark: Long, val flow: Long = 0xFF30B0C7) {
    COPPER("copper", "Copper", 0xFFB86D3C, 0xFFE29961),
    BLUE("blue", "Blue", 0xFF0A6CFF, 0xFF5AA2FF, 0xFF25B7A5),
    GREEN("green", "Green", 0xFF2E9E5B, 0xFF4CC17D, 0xFF3A86FF),
    PURPLE("purple", "Purple", 0xFF7B5CE0, 0xFFA58BFF),
    RED("red", "Red", 0xFFD6403A, 0xFFFF6B63),
    GRAPHITE("graphite", "Graphite", 0xFF5F6368, 0xFFA8ADB3);

    companion object {
        fun fromRaw(raw: String?) = entries.firstOrNull { it.raw == raw } ?: COPPER
    }
}

/** How the brew cues sound (Settings → Sound & haptics). */
enum class SoundTheme(val raw: String, val title: String) {
    CHIME("chime", "Chime"),
    MARIMBA("marimba", "Marimba"),
    BOWL("bowl", "Singing bowl"),
    SOFT("soft", "Soft"),
    DIGITAL("digital", "Digital"),
}

data class AppSettings(
    val autoStartThreshold: Double = 1.5,
    val pingLeadMode: PingLeadMode = PingLeadMode.AUTO,
    val pingLeadGrams: Double = 3.0,
    val reactionTime: Double = 0.6,
    val soundEnabled: Boolean = true,
    val hapticsEnabled: Boolean = true,
    val soundVolume: Double = 0.8,
    val soundTheme: SoundTheme = SoundTheme.CHIME,
    val silentModeSound: Boolean = true,
    val countdownTicks: Boolean = false,
    /** With a scale, a brew starts by weighing the beans (can be skipped). */
    val weighBeansFirst: Boolean = true,
    /** Hario Switch: 3-2-1 ticks before the valve opens or closes, even when ticks before every step are off. */
    val valveCountdown: Boolean = true,
    val voicePrompts: Boolean = false,
    /** Announce the next step a few seconds ahead. */
    val voicePreview: Boolean = true,
    /** Recipe list filter by brewer type (raw value, "" = all). */
    val recipeFilter: String = "",
    val finishPing: Boolean = true,
    val keepAwake: Boolean = true,
    /** Minutes after a brew until the reminder to review it; 0 = off. */
    val reviewReminderMinutes: Int = 30,
    val onboardingDone: Boolean = false,
    val setupBannerDismissed: Boolean = false,
    val quickWeighAutoStart: Boolean = true,
    val chartShowsFlow: Boolean = true,
    val onlineRecipes: Boolean = true,
    val espressoPressureEnabled: Boolean = false,
    val autoStopShot: Boolean = true,
    val shotStopLag: Double = 1.0,
    /** Learn the stop lead from each shot the app stops (StopLagLearner). */
    val shotStopLearn: Boolean = true,
    val rinsePaper: Boolean = true,
    val darkMode: DarkMode = DarkMode.SYSTEM,
    val accent: AccentChoice = AccentChoice.COPPER,
    val steamAfterShot: SteamAfterShot = SteamAfterShot.ASK,
    /** Settings → Pressure view. */
    val pressureFocus: com.brewlog.app.analysis.PressureFocusMode = com.brewlog.app.analysis.PressureFocusMode.AUTOMATIC,
    /** A button on the live chart, and turning the phone, show the charts full screen in landscape. */
    val landscapeChart: Boolean = true,
    /** The TDS reading and extraction are off unless you say you have a refractometer; null = never asked. */
    val refractometer: Boolean? = null,
    /** Settings → Appearance: the festive look ([seasonTheme] = Season.raw, empty = by date) and its parts. */
    val seasonal: Boolean = true,
    val seasonTheme: String = "",
    val seasonHats: Boolean = true,
    val seasonFalling: Boolean = true,
    val seasonTaps: Boolean = true,
    /** Suggests beans for today; [dailyBeanDone] = the moment one was taken or dismissed (DailyBean.moment). */
    val dailyBean: Boolean = true,
    val dailyBeanDone: String = "",
)

/** Settings → After the shot: switch GaggiMate to steam for the milk. */
enum class SteamAfterShot(val raw: String, val title: String) {
    ASK("ask", "Ask"),
    STEAM("steam", "Switch to steam"),
    OFF("off", "Off"),
}

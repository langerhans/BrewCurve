package com.brewlog.app.domain

import kotlinx.serialization.EncodeDefault
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.Transient
import kotlin.math.abs
import kotlin.math.max

// Port of BrewCurve/Models/Models.swift (value types + persisted records).

/** A text of a built-in recipe or preset in the language of the app. One the user wrote isn't in the file and stays, also with a "|" in it. */
internal fun builtIn(text: String): String = if ('|' in text) text else tr(text)

@Serializable
enum class RoastLevel(val english: String, private val shown: () -> String) {
    @SerialName("light") LIGHT("Light", { tr("Light|roast") }),
    @SerialName("mediumLight") MEDIUM_LIGHT("Medium-light", { tr("Medium-light|roast") }),
    @SerialName("medium") MEDIUM("Medium", { tr("Medium|roast") }),
    @SerialName("mediumDark") MEDIUM_DARK("Medium-dark", { tr("Medium-dark|roast") }),
    @SerialName("dark") DARK("Dark", { tr("Dark|roast") });

    val displayName: String get() = shown()

    /** 0 = lightest, 4 = darkest */
    val index: Int get() = ordinal
}

@Serializable
enum class ProcessMethod(val english: String, private val shown: () -> String) {
    @SerialName("washed") WASHED("Washed", { tr("Washed") }),
    @SerialName("natural") NATURAL("Natural", { tr("Natural") }),
    @SerialName("honey") HONEY("Honey", { tr("Honey") }),
    @SerialName("anaerobic") ANAEROBIC("Anaerobic", { tr("Anaerobic") }),
    @SerialName("other") OTHER("Other", { tr("Other") });

    val displayName: String get() = shown()
}

@Serializable
enum class EquipmentType(private val shown: () -> String) {
    @SerialName("brewer") BREWER({ tr("Brewers") }),
    @SerialName("grinder") GRINDER({ tr("Grinders") }),
    @SerialName("kettle") KETTLE({ tr("Kettles") }),
    @SerialName("filter") FILTER({ tr("Filters") }),
    @SerialName("scale") SCALE({ tr("Scales") }),
    @SerialName("water") WATER({ tr("Water") });

    val displayName: String get() = shown()
}

/** How fast water passes through a filter paper. This has a big effect on drawdown time. */
@Serializable
enum class FilterFlow(private val shown: () -> String) {
    @SerialName("fast") FAST({ tr("Fast") }),
    @SerialName("medium") MEDIUM({ tr("Medium") }),
    @SerialName("slow") SLOW({ tr("Slow") });

    val displayName: String get() = shown()

    /** "Fast flow". */
    val flowText: String get() = when (this) {
        FAST -> tr("Fast flow")
        MEDIUM -> tr("Medium flow")
        SLOW -> tr("Slow flow")
    }
}

enum class PaperShape { CONE, FLAT, CHEMEX }

/** How a grinder's setting is expressed. */
@Serializable
enum class GrindUnit(val english: String, private val shown: () -> String, internal val word: String) {
    @SerialName("clicks") CLICKS("Clicks", { tr("Clicks") }, "clicks"),
    @SerialName("numbers") NUMBERS("Numbers", { tr("Numbers") }, ""),
    @SerialName("dial") DIAL("Dial", { tr("Dial") }, ""),
    @SerialName("microns") MICRONS("Microns", { tr("Microns") }, "µm");

    val displayName: String get() = shown()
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
    /** The range of a preset in the language of the app; your own as you wrote it. */
    val shownRange: String get() = builtIn(rangeNote)

    private val decimals: Int get() = if (step < 1) (if (step < 0.1) 2 else 1) else 0

    /** "24" or "7.5", without the unit. */
    fun number(value: Double): String = num(fmtDecimals(value, decimals))

    fun format(value: Double): String {
        val number = number(value)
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
enum class TasteFeedback(val english: String, private val shown: () -> String, private val shownDetail: () -> String) {
    @SerialName("perfect") PERFECT("Got the best out of it", { tr("Got the best out of it") }, { tr("Nothing left to change: these settings become your reference") }),
    @SerialName("sour") SOUR("Too sour", { tr("Too sour") }, { tr("Sharp, salty, thin, short finish") }),
    @SerialName("bitter") BITTER("Too bitter", { tr("Too bitter") }, { tr("Harsh, burnt, lingering bitterness") }),
    @SerialName("weak") WEAK("Too weak", { tr("Too weak") }, { tr("Watery, lacking flavour") }),
    @SerialName("strong") STRONG("Too strong", { tr("Too strong") }, { tr("Heavy, intense, muddy") }),
    @SerialName("astringent") ASTRINGENT("Dry / astringent", { tr("Dry / astringent") }, { tr("Drying, rough, mouth-puckering") }),
    @SerialName("flat") FLAT("Flat / dull", { tr("Flat / dull") }, { tr("Lifeless, hollow, no sparkle") });

    val title: String get() = shown()
    val subtitle: String get() = shownDetail()
}

/** What can be scored one by one, by how strongly it came through (1–5). */
enum class TasteAspect(val key: String, private val shown: () -> String) {
    AROMA("aroma", { tr("Aroma") }),
    SWEETNESS("sweetness", { tr("Sweetness") }),
    ACIDITY("acidity", { tr("Acidity") }),
    BODY("body", { tr("Body") }),
    AFTERTASTE("aftertaste", { tr("Aftertaste") });

    val title: String get() = shown()
}

/** How good the coffee itself is. A well brewed cup can still be nothing special. */
@Serializable
enum class BeanVerdict(private val shown: () -> String) {
    @SerialName("standout") STANDOUT({ tr("Standout") }),
    @SerialName("solid") SOLID({ tr("Solid") }),
    @SerialName("ordinary") ORDINARY({ tr("Nothing special") });

    val title: String get() = shown()
}

@Serializable
enum class BuyAgain(private val shown: () -> String) {
    @SerialName("yes") YES({ tr("Buy again") }),
    @SerialName("maybe") MAYBE({ tr("Maybe") }),
    @SerialName("no") NO({ tr("Not again") });

    val title: String get() = shown()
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

    /** "4" or "4.5" ("4,5" in German). */
    fun text(score: Double): String = num(plain(score))

    /** "4.5" in every language: for the question to Claude, which is in English. */
    fun plain(score: Double): String = if (score == kotlin.math.floor(score)) score.toInt().toString() else fmt1(score)

    fun word(score: Double): String = when {
        score < 0.5 -> tr("Tap or slide to rate")
        score < 1.5 -> tr("Not for me")
        score < 2.5 -> tr("Below average")
        score < 3.5 -> tr("Decent")
        score < 4.5 -> tr("Good")
        score < 5 -> tr("Great")
        else -> tr("Outstanding")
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
    /** What the bag cost, in your own currency; null = not entered. */
    val price: Double? = null,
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

    /** Whole days on the calendar. Null without a roast date, and once the beans are in the freezer: they hardly age there. */
    fun daysOffRoast(now: Long = currentTimeMillis()): Int? =
        roastDate?.takeIf { frozenAt == null || now < frozenAt }?.let { calendarDays(it, now) }

    /** "Frozen", "Ready in 9 days" or "16 d off roast"; null without a roast date. */
    val ageText: String? get() = if (isFrozen) tr("Frozen") else daysOffRoast()?.let(BeanAge::text)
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
    /** Set on iPhone and kept here, so a sync doesn't lose it. */
    val isFavorite: Boolean? = null,
    val externalId: String? = null,
    @EncodeDefault val createdAt: Long = currentTimeMillis(),
) {
    val subtitle: String
        get() = when (type) {
            EquipmentType.FILTER -> listOfNotNull(
                filterFlow?.flowText,
                when (idealRoast) {
                    RoastLevel.LIGHT -> tr("for light roasts")
                    RoastLevel.MEDIUM_LIGHT -> tr("for medium-light roasts")
                    RoastLevel.MEDIUM -> tr("for medium roasts")
                    RoastLevel.MEDIUM_DARK -> tr("for medium-dark roasts")
                    RoastLevel.DARK -> tr("for dark roasts")
                    null -> null
                },
            ).joinToString(" · ")
            EquipmentType.GRINDER -> tr("Adjust in steps of {step}", "step" to grinder.formatDelta(grinder.adjustStep)) +
                if (grinder.rangeNote.isEmpty()) "" else " · " + tr("pour-over {range}", "range" to grinder.shownRange)
            EquipmentType.BREWER -> method?.displayName ?: ""
            else -> shownNotes
        }

    /** The notes of a preset in the language of the app; your own as you wrote them. */
    val shownNotes: String get() = builtIn(notes)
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
    /** Milk drink: the milk weighed after the shot, in grams. Set on iPhone and kept here, so a sync doesn't lose it. */
    val milkWeight: Double? = null,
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

    /** The gear chosen while editing. Its name and details follow; null = none. Unchanged gear stays, also when it was deleted since. */
    fun withGear(brewerId: String?, grinderId: String?, filterId: String?, gear: List<Equipment>): Brew {
        var brew = this
        if (brewerId != this.brewerId) {
            val item = gear.firstOrNull { it.id == brewerId }
            brew = brew.copy(brewerId = item?.id, brewerName = item?.name ?: "")
        }
        if (grinderId != this.grinderId) {
            val item = gear.firstOrNull { it.id == grinderId }
            brew = brew.copy(grinderId = item?.id, grinderName = item?.name ?: "", grinderSpec = item?.grinder)
        }
        if (filterId != this.filterId) {
            val item = gear.firstOrNull { it.id == filterId }
            brew = brew.copy(filterId = item?.id, filterName = item?.name ?: "", filterFlow = item?.filterFlow, filterIdealRoast = item?.idealRoast)
        }
        return brew
    }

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

enum class PingLeadMode(val raw: String, private val shown: () -> String) {
    AUTO("auto", { tr("Automatic (flow based)") }),
    FIXED("fixed", { tr("Fixed grams") });

    val title: String get() = shown()
}

enum class DarkMode(val raw: String, private val shown: () -> String) {
    SYSTEM("system", { tr("System") }),
    LIGHT("light", { tr("Light|mode") }),
    DARK("dark", { tr("Dark|mode") });

    val title: String get() = shown()
}

/** The app's accent color (Settings → Appearance), as sRGB hex for light and dark mode, plus the matching color for flow rates (the second data color next to
 * the accent). Same colors as on iOS. */
enum class AccentChoice(val raw: String, private val shown: () -> String, val light: Long, val dark: Long, val flow: Long = 0xFF30B0C7) {
    COPPER("copper", { tr("Copper") }, 0xFFBC6A30, 0xFFE79756),
    BLUE("blue", { tr("Blue") }, 0xFF246DF7, 0xFF65A2F7, 0xFF25B7A5),
    GREEN("green", { tr("Green") }, 0xFF429D50, 0xFF5DBF72, 0xFF3A86FF),
    PURPLE("purple", { tr("Purple") }, 0xFF805CD8, 0xFFAB8AF7),
    RED("red", { tr("Red") }, 0xFFDB392B, 0xFFFF6657),
    GRAPHITE("graphite", { tr("Graphite") }, 0xFF636263, 0xFFADACAE);

    val title: String get() = shown()

    companion object {
        fun fromRaw(raw: String?) = entries.firstOrNull { it.raw == raw } ?: COPPER
    }
}

/** How the brew cues sound (Settings → Sound & haptics). */
enum class SoundTheme(val raw: String, private val shown: () -> String) {
    CHIME("chime", { tr("Chime") }),
    MARIMBA("marimba", { tr("Marimba") }),
    BOWL("bowl", { tr("Singing bowl") }),
    SOFT("soft", { tr("Soft|sound") }),
    DIGITAL("digital", { tr("Digital") });

    val title: String get() = shown()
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
enum class SteamAfterShot(val raw: String, private val shown: () -> String) {
    ASK("ask", { tr("Ask") }),
    STEAM("steam", { tr("Switch to steam") }),
    OFF("off", { tr("Off") });

    val title: String get() = shown()
}

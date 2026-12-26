package com.brewlog.app

import com.brewlog.app.domain.EquipmentType
import android.app.Application
import android.content.Context
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.brewlog.app.domain.DarkMode
import com.brewlog.app.audio.Haptics
import com.brewlog.app.audio.SoundPlayer
import com.brewlog.app.brewing.BrewCue
import com.brewlog.app.brewing.BrewSession
import com.brewlog.app.data.AppUpdater
import com.brewlog.app.data.BrewRepository
import com.brewlog.app.data.BrewSetupState
import com.brewlog.app.data.SetupScope
import com.brewlog.app.data.SettingsRepository
import com.brewlog.app.domain.Equipment
import com.brewlog.app.domain.Lang
import com.brewlog.app.domain.Recipe
import com.brewlog.app.domain.RecipeLibrary
import com.brewlog.app.scale.ScaleManager
import com.brewlog.app.ui.AppRoot
import com.brewlog.app.ui.theme.BrewCurveTheme
import com.brewlog.app.ui.theme.BrewCurveTypography
import kotlinx.coroutines.MainScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.launch
import kotlin.concurrent.thread

/** Everything the brew needs, frozen when "Start brew" is pressed. */
data class BrewConfig(
    val recipe: Recipe,
    val dose: Double,
    val waterTemp: Double,
    val beanId: String?,
    val brewer: Equipment?,
    val grinder: Equipment?,
    val filter: Equipment?,
    val grindValue: Double?,
    val grindText: String,
    val water: Equipment? = null,
    /** The dose the recipe was written for; its notes still name those amounts. */
    val recipeDose: Double = 0.0,
)

/** Simple manual dependency container, created once per process. */
class AppContainer(context: Context) {
    val scope = MainScope()
    private val appContext = context.applicationContext
    private val prefs = context.getSharedPreferences("brewlog", Context.MODE_PRIVATE)
    /** Small app preferences outside AppSettings (e.g. the AI web search switch). */
    val preferences get() = prefs

    val settings = SettingsRepository(prefs)
    /** Learned stop leads per machine and scale (see StopLagLearner). */
    val stopLags = object : com.brewlog.app.brewing.StopLagStore {
        override fun get(key: String) = com.brewlog.app.domain.StopLagLearner.decode(prefs.getString("shotStopLag.learned", null))[key]
        override fun put(key: String, learned: com.brewlog.app.domain.StopLagLearner.Learned) {
            val all = com.brewlog.app.domain.StopLagLearner.decode(prefs.getString("shotStopLag.learned", null)) + (key to learned)
            prefs.edit().putString("shotStopLag.learned", com.brewlog.app.domain.StopLagLearner.encode(all)).apply()
        }
    }
    val bundledRecipes: List<Recipe> = context.assets.open("recipes.json").bufferedReader().use { RecipeLibrary.parse(it.readText()) }
    init {
        loadLanguage(prefs.getString("language", null) ?: "en")
        // The weights of the brew tips.
        com.brewlog.app.analysis.AdviceNet.load(context.assets.open("advice.json").bufferedReader().use { it.readText() })
    }

    /** English until another language is picked in Settings. The screens are built anew when it changes. */
    private val _language = MutableStateFlow(Lang.language)
    val language = _language.asStateFlow()

    fun setLanguage(language: String) {
        prefs.edit().putString("language", language).apply()
        loadLanguage(language)
        _language.value = Lang.language
        updateWidgets(force = true)
    }

    private fun loadLanguage(language: String) = Lang.load(language) { name ->
        appContext.assets.open("lang/$name.json").bufferedReader().use { it.readText() }
    }

    val recipeFeed = com.brewlog.app.data.RecipeFeed(
        bundledRecipes = bundledRecipes,
        cacheDirectory = context.filesDir,
        prefs = prefs,
        isEnabled = { settings.current.onlineRecipes },
        scope = scope,
    )
    val presets: List<Recipe> get() = recipeFeed.presets.value
    val repository = BrewRepository(context.filesDir, scope)
    init {
        // One-time: the 1Zpresso ZP6 Special's filter starting point is 5.5 now (was 4.5). A grinder that still has
        // the old preset value gets the new one; one changed by hand stays.
        if (!prefs.getBoolean("migration.zp6Start55", false)) {
            repository.update { d ->
                d.copy(equipment = d.equipment.map { e ->
                    val zp6 = e.name.lowercase().replace(" ", "").contains("zp6")
                    if (e.type == EquipmentType.GRINDER && zp6 && e.grinder.defaultGrind == 4.5) {
                        e.copy(grinder = e.grinder.copy(defaultGrind = 5.5))
                    } else e
                })
            }
            prefs.edit().putBoolean("migration.zp6Start55", true).apply()
        }
    }
    val scale = ScaleManager(context.applicationContext, prefs, scope)
    val pressure = com.brewlog.app.scale.PressureManager(context.applicationContext, prefs, scope)
    val secrets = com.brewlog.app.sync.SecretStore(prefs)
    val machine = com.brewlog.app.machine.MachineManager(prefs, context.applicationContext, { presets }, secrets)
    val sound = SoundPlayer { settings.current }
    val haptics = Haptics(context.applicationContext) { settings.current }
    val setup = BrewSetupState(prefs, presets, SetupScope.POUR_OVER).also { it.restoreCustom(repository.data.value.customRecipes) }
    val espressoSetup = BrewSetupState(prefs, presets, SetupScope.ESPRESSO).also { it.restoreCustom(repository.data.value.customRecipes) }

    private val _brewMode = mutableStateOf(prefs.getString("brewMode", "filter") ?: "filter")
    var brewMode: String
        get() = _brewMode.value
        set(value) {
            _brewMode.value = value
            prefs.edit().putString("brewMode", value).apply()
        }

    val activeSetup: BrewSetupState
        get() = if (brewMode == "espresso") espressoSetup else setup

    val gitSync = com.brewlog.app.sync.GitSync(prefs, secrets, repository) { presets }

    /** Git backup after a brew, when automatic sync is on, and fresh widgets. */
    fun syncAfterBrew() {
        scope.launch { gitSync.syncIfEnabled() }
        updateWidgets()
    }

    fun updateWidgets(force: Boolean = false) {
        val s = activeSetup
        val setupInfo = com.brewlog.app.domain.WidgetSnapshot.Setup(
            recipeName = s.recipe.name,
            dose = s.dose,
        )
        scope.launch {
            com.brewlog.app.widget.WidgetSync.update(appContext, repository.data.value, s.beanId, setupInfo, force)
        }
    }

    /** A brewlog:// link from a widget, handled by the navigation once it's ready. */
    val pendingLink = kotlinx.coroutines.flow.MutableStateFlow<String?>(null)

    init {
        if (BrewSetupState.moveEspressoRecipe(setup, espressoSetup, presets)) {
            brewMode = "espresso"
        }
        pressure.setEnabled(settings.current.espressoPressureEnabled)
        // Whoever logged a TDS reading before that setting existed keeps the fields.
        if (settings.current.refractometer == null) {
            val used = repository.data.value.brews.any { it.tds != null }
            settings.update { it.copy(refractometer = used) }
        }
        machine.start()
        scope.launch {
            // Once it is quiet: sliding a rating changes the data many times a second.
            repository.data.collectLatest {
                delay(1_000)
                updateWidgets()
            }
        }
    }

    /** Set when a shot is done and Settings → After the shot is "Ask": AppRoot asks to switch the machine to steam. */
    val steamPrompt = mutableStateOf(false)

    /** The live brew lives here, not in the UI, so it goes on without the screen. */
    var activeBrew by mutableStateOf<com.brewlog.app.brewing.LiveBrew?>(null)
        private set
    /** The brew just saved: the live screen goes on to its rating, also when it only opens again later. */
    var finishedBrew: String? = null
    /** The app is on the screen. */
    var inFront = false

    fun startBrew(config: BrewConfig, session: BrewSession) {
        finishedBrew = null
        activeBrew = com.brewlog.app.brewing.LiveBrew(config, session, this, appContext).also { it.start() }
    }

    fun brewEnded(savedAs: String?) {
        finishedBrew = savedAs
        activeBrew = null
    }

    /** "Brew this" on a recipe: the Brew tab starts the brew as soon as it shows. */
    var startBrewRequested by mutableStateOf(false)

    val voice = com.brewlog.app.audio.VoicePrompter(context, { settings.current })

    fun cue(cue: BrewCue) {
        sound.play(cue)
        haptics.play(cue)
    }

    fun allRecipes(): List<Recipe> = repository.data.value.customRecipes + presets
}

class BrewCurveApplication : Application() {
    lateinit var container: AppContainer
        private set

    override fun onCreate() {
        super.onCreate()
        container = AppContainer(this)
        container.recipeFeed.syncIfNeeded()
        // Not right away: the installer may still be reading the last one.
        thread(name = "old updates") { AppUpdater.deleteDownloads(this, olderThan = System.currentTimeMillis() - 86_400_000) }
    }
}

val LocalContainer = staticCompositionLocalOf<AppContainer> { error("AppContainer not provided") }

class MainActivity : ComponentActivity() {
    private val container get() = (application as BrewCurveApplication).container

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        handleLink(intent)
    }

    override fun onStart() {
        super.onStart()
        container.inFront = true
        container.machine.laMarzocco.appInFront(true)
    }

    override fun onStop() {
        super.onStop()
        container.inFront = false
        container.machine.laMarzocco.appInFront(false)
        container.updateWidgets()
    }

    private fun handleLink(intent: android.content.Intent?) {
        val uri = intent?.data ?: return
        if (uri.scheme != "brewlog") return
        // A review reminder: brewlog://review/<brew id>.
        container.pendingLink.value = if (uri.host == "review") "review/${uri.lastPathSegment.orEmpty()}" else uri.host
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        if (savedInstanceState == null) handleLink(intent)
        setContent {
            val settings by container.settings.settings.collectAsStateWithLifecycle()
            val isDark = when (settings.darkMode) {
                DarkMode.SYSTEM -> isSystemInDarkTheme()
                DarkMode.LIGHT -> false
                DarkMode.DARK -> true
            }
            CompositionLocalProvider(LocalContainer provides container) {
                BrewCurveTheme(darkTheme = isDark, accent = settings.accent, typography = BrewCurveTypography) {
                    val language by container.language.collectAsStateWithLifecycle()
                    key(language) { AppRoot() }
                }
            }
        }
    }
}

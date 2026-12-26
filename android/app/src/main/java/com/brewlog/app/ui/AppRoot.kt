package com.brewlog.app.ui

import com.brewlog.app.ui.components.movesNextToList
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.core.VisibilityThreshold
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.ui.unit.IntOffset
import androidx.navigation.NavBackStackEntry
import com.brewlog.app.ui.screens.BeanDetailScreen
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import com.brewlog.app.ui.components.AppTour
import com.brewlog.app.ui.components.AppTourOverlay
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ListAlt
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.filled.Build
import androidx.compose.material.icons.filled.Eco
import androidx.compose.material.icons.filled.WaterDrop
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.ui.unit.dp
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import com.brewlog.app.BuildConfig
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.TextButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.navigation.NavHostController
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import com.brewlog.app.LocalContainer
import com.brewlog.app.domain.tr
import com.brewlog.app.ui.screens.AiSettingsScreen
import com.brewlog.app.ui.screens.BeanAdviceScreen
import com.brewlog.app.ui.screens.BeanEditorScreen
import com.brewlog.app.ui.screens.BeanListScreen
import com.brewlog.app.ui.screens.BrewDetailScreen
import com.brewlog.app.ui.screens.ExtractionCalculatorScreen
import com.brewlog.app.ui.screens.GitBackupScreen
import com.brewlog.app.ui.screens.GrindConverterScreen
import com.brewlog.app.ui.screens.WaterCalculatorScreen
import com.brewlog.app.ui.screens.BrewEditorScreen
import com.brewlog.app.ui.screens.BrewSetupScreen
import com.brewlog.app.ui.screens.EquipmentEditorScreen
import com.brewlog.app.ui.screens.GearScreen
import com.brewlog.app.ui.screens.JournalScreen
import com.brewlog.app.ui.screens.LiveBrewScreen
import com.brewlog.app.ui.screens.OnboardingScreen
import com.brewlog.app.ui.screens.PresetPickerScreen
import com.brewlog.app.ui.screens.QuickWeighScreen
import com.brewlog.app.ui.screens.RecipeDetailScreen
import com.brewlog.app.ui.screens.RecipeEditorScreen
import com.brewlog.app.ui.screens.RecipeListScreen
import com.brewlog.app.ui.screens.RecipePickerScreen
import com.brewlog.app.ui.screens.SettingsScreen

object Routes {
    const val BREW = "brew"
    const val RECIPES = "recipes"
    const val JOURNAL = "journal"
    const val BEANS = "beans"
    const val GEAR = "gear"
    const val ONBOARDING = "onboarding"
    const val WEIGH = "weigh"
    const val LIVE = "live"
    const val RECIPE_PICKER = "recipePicker"
    const val PRESETS = "presets"
    const val SETTINGS = "settings"
    const val NEW = "new"
    const val TOOLS_EXTRACTION = "tools/extraction"
    const val TOOLS_WATER = "tools/water"
    const val TOOLS_GRIND = "tools/grind"
    const val GIT_BACKUP = "settings/git"
    const val AI = "settings/ai"
    const val DELETED = "deleted"

    fun brewDetail(id: String, isNew: Boolean = false) = "brewDetail/$id?isNew=$isNew"
    fun compare(id: String) = "compare/$id"
    fun brewEditor(id: String) = "brewEditor/$id"
    fun recipe(id: String) = "recipe/$id"
    fun recipeEditor(id: String, duplicate: Boolean = false) = "recipeEditor/$id?duplicate=$duplicate"
    fun bean(id: String) = "bean/$id"
    fun beanPage(id: String) = "beanPage/$id"
    fun equipment(id: String) = "equipment/$id"
    fun beanAdvice(id: String) = "beanAdvice/$id"
}

private data class Tab(val route: String, val icon: ImageVector, val label: () -> String)

private val tabs = listOf(
    Tab(Routes.BREW, Icons.Filled.WaterDrop) { tr("Brew") },
    Tab(Routes.RECIPES, Icons.AutoMirrored.Filled.MenuBook) { tr("Recipes") },
    Tab(Routes.JOURNAL, Icons.AutoMirrored.Filled.ListAlt) { tr("Journal") },
    Tab(Routes.BEANS, Icons.Filled.Eco) { tr("Beans") },
    Tab(Routes.GEAR, Icons.Filled.Build) { tr("Gear") },
)

@Composable
fun AppRoot() {
    val container = LocalContainer.current
    val nav = rememberNavController()
    val backStack by nav.currentBackStackEntryAsState()
    val currentRoute = backStack?.destination?.route
    val startDestination = remember { if (container.settings.current.onboardingDone) Routes.BREW else Routes.ONBOARDING }

    LaunchedEffect(Unit) { container.scale.start() }
    // After an update that changed something on Android: what's new, once per version.
    val context = androidx.compose.ui.platform.LocalContext.current
    var whatsNew by remember {
        val notes = runCatching { context.assets.open("whats-new.json").bufferedReader().use { it.readText() } }
            .getOrNull()?.let { com.brewlog.app.domain.WhatsNew.parse(it) }
        val prefs = container.preferences
        val pending = com.brewlog.app.domain.WhatsNew.pending(
            notes, BuildConfig.VERSION_NAME, prefs.getString("whatsNew.lastSeenVersion", null),
            container.settings.current.onboardingDone,
        )
        prefs.edit().putString("whatsNew.lastSeenVersion", BuildConfig.VERSION_NAME).apply()
        mutableStateOf(pending)
    }
    whatsNew?.let { notes ->
        AlertDialog(
            onDismissRequest = { whatsNew = null },
            title = { Text(tr("What's new in {version}", "version" to notes.version)) },
            text = { Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { notes.android.forEach { Text("• $it") } } },
            confirmButton = { TextButton(onClick = { whatsNew = null }) { Text(tr("Continue")) } },
        )
    }
    // After a shot (Settings → After the shot: Ask): offer to switch the machine to steam for the milk.
    if (container.steamPrompt.value) {
        val dismiss = { container.steamPrompt.value = false }
        AlertDialog(
            onDismissRequest = dismiss,
            title = { Text(tr("Switch to steam?")) },
            text = { Text(tr("{machine} heats up for steaming the milk while you rate the shot.", "machine" to container.machine.displayName)) },
            confirmButton = {
                TextButton(onClick = { container.machine.setMode(com.brewlog.app.machine.MachineMode.STEAM); dismiss() }) { Text(tr("Steam")) }
            },
            dismissButton = {
                Row {
                    TextButton(onClick = {
                        container.settings.update { it.copy(steamAfterShot = com.brewlog.app.domain.SteamAfterShot.STEAM) }
                        container.machine.setMode(com.brewlog.app.machine.MachineMode.STEAM)
                        dismiss()
                    }) { Text(tr("Always")) }
                    TextButton(onClick = dismiss) { Text(tr("Not now")) }
                }
            },
        )
    }
    // Closed and opened again during a brew: back to it, or to its rating if it is done.
    LaunchedEffect(Unit) {
        // Opened from the review reminder or a widget: that leads elsewhere.
        if (container.activeBrew == null && container.pendingLink.value != null) container.finishedBrew = null
        if ((container.activeBrew != null || container.finishedBrew != null) && nav.currentDestination?.route != Routes.LIVE) nav.navigate(Routes.LIVE)
    }
    // Widgets open the app with brewlog://brew, …/weigh, …/journal or …/beans.
    val link by container.pendingLink.collectAsState()
    LaunchedEffect(link) {
        val target = link ?: return@LaunchedEffect
        container.pendingLink.value = null
        if (!container.settings.current.onboardingDone || container.activeBrew != null) return@LaunchedEffect
        // The live screen may close before it gets to this, and the old brew would open again next time.
        container.finishedBrew = null
        when (target) {
            "brew", "start" -> nav.switchTab(Routes.BREW)
            "journal" -> nav.switchTab(Routes.JOURNAL)
            "beans" -> nav.switchTab(Routes.BEANS)
            "weigh" -> { nav.switchTab(Routes.BREW); nav.navigate(Routes.WEIGH) }
            else -> if (target.startsWith("review/")) {
                val id = target.removePrefix("review/")
                if (id.isNotEmpty() && container.repository.data.value.brews.any { it.id == id }) {
                    nav.switchTab(Routes.JOURNAL)
                    nav.navigate(Routes.brewDetail(id))
                }
            }
        }
    }

    Box(Modifier.fillMaxSize()) {
    Scaffold(
        contentWindowInsets = WindowInsets(0),
        containerColor = MaterialTheme.colorScheme.background,
        bottomBar = {
            if (tabs.any { it.route == currentRoute }) {
                NavigationBar {
                    tabs.forEach { tab ->
                        NavigationBarItem(
                            selected = currentRoute == tab.route,
                            onClick = { nav.switchTab(tab.route) },
                            icon = { Icon(tab.icon, contentDescription = null) },
                            label = { Text(tab.label()) },
                        )
                    }
                }
            }
        },
    ) { padding ->
        NavHost(
            nav, startDestination = startDestination, modifier = Modifier.padding(padding).consumeWindowInsets(padding),
            // Tabs slide a little towards the one you tap, pages push in from the right, the brew comes up from below.
            enterTransition = {
                val by = tabStep(initialState, targetState)
                when {
                    by != 0 -> slideInHorizontally(pageSpring) { by * it / 5 } + fadeIn(tween(200)) + scaleIn(pageScale, 0.97f)
                    isBrewing(targetState) -> slideInVertically(pageSpring) { it / 3 } + fadeIn(tween(220))
                    else -> slideInHorizontally(pageSpring) { it } + fadeIn(tween(200))
                }
            },
            exitTransition = {
                val by = tabStep(initialState, targetState)
                when {
                    by != 0 -> slideOutHorizontally(pageSpring) { -by * it / 5 } + fadeOut(tween(120))
                    isBrewing(targetState) -> fadeOut(tween(200)) + scaleOut(pageScale, 0.94f)
                    else -> slideOutHorizontally(pageSpring) { -it / 4 } + fadeOut(tween(200))
                }
            },
            popEnterTransition = {
                if (isBrewing(initialState)) fadeIn(tween(200)) + scaleIn(pageScale, 0.94f)
                else slideInHorizontally(pageSpring) { -it / 4 } + fadeIn(tween(200))
            },
            popExitTransition = {
                if (isBrewing(initialState)) slideOutVertically(pageSpring) { it / 3 } + fadeOut(tween(180))
                else slideOutHorizontally(pageSpring) { it } + fadeOut(tween(200))
            },
        ) {
            composable(Routes.ONBOARDING) {
                OnboardingScreen(
                    onFinish = { showTour ->
                        nav.navigate(Routes.BREW) { popUpTo(Routes.ONBOARDING) { inclusive = true } }
                        if (showTour) AppTour.start(espresso = container.brewMode == "espresso")
                    },
                    onJustWeigh = {
                        nav.navigate(Routes.BREW) { popUpTo(Routes.ONBOARDING) { inclusive = true } }
                        nav.navigate(Routes.WEIGH)
                    },
                )
            }
            composable(Routes.BREW) { BrewSetupScreen(nav) }
            composable(Routes.RECIPES) { entry -> RecipeListScreen(nav, entry) }
            composable(Routes.JOURNAL) { entry -> JournalScreen(nav, entry) }
            composable(Routes.BEANS) { entry -> BeanListScreen(nav, entry) }
            composable(Routes.GEAR) { GearScreen(nav) }
            composable(Routes.WEIGH) { QuickWeighScreen(onClose = { nav.popBackStack() }) }
            composable(Routes.LIVE) { LiveBrewScreen(nav) }
            composable(Routes.RECIPE_PICKER) { RecipePickerScreen(nav) }
            composable(Routes.PRESETS) { PresetPickerScreen(nav) }
            composable(Routes.SETTINGS) { SettingsScreen(nav) }
            composable(Routes.TOOLS_EXTRACTION) { ExtractionCalculatorScreen(nav) }
            composable(Routes.TOOLS_WATER) { WaterCalculatorScreen(nav) }
            composable(Routes.TOOLS_GRIND) { GrindConverterScreen(nav) }
            composable(Routes.GIT_BACKUP) { GitBackupScreen(nav) }
            composable(Routes.DELETED) { com.brewlog.app.ui.screens.RecentlyDeletedScreen(nav) }
            composable(Routes.AI) { AiSettingsScreen(nav) }
            composable("beanAdvice/{id}") { entry -> BeanAdviceScreen(nav, entry.arguments?.getString("id").orEmpty()) }
            composable(
                "brewDetail/{id}?isNew={isNew}",
                arguments = listOf(navArgument("isNew") { type = NavType.BoolType; defaultValue = false }),
            ) { entry ->
                val id = entry.arguments?.getString("id").orEmpty()
                val isNew = entry.arguments?.getBoolean("isNew") ?: false
                if (isNew || !movesNextToList(nav, Routes.JOURNAL, id)) BrewDetailScreen(nav, id, isNew)
            }
            composable("compare/{id}") { entry -> com.brewlog.app.ui.screens.CompareScreen(nav, entry.arguments?.getString("id").orEmpty()) }
            composable("brewEditor/{id}") { entry ->
                BrewEditorScreen(nav, entry.arguments?.getString("id").orEmpty())
            }
            composable("recipe/{id}") { entry ->
                val id = entry.arguments?.getString("id").orEmpty()
                if (!movesNextToList(nav, Routes.RECIPES, id)) RecipeDetailScreen(nav, id)
            }
            composable(
                "recipeEditor/{id}?duplicate={duplicate}",
                arguments = listOf(navArgument("duplicate") { type = NavType.BoolType; defaultValue = false }),
            ) { entry ->
                RecipeEditorScreen(nav, entry.arguments?.getString("id").orEmpty(), entry.arguments?.getBoolean("duplicate") ?: false)
            }
            composable("bean/{id}") { entry -> BeanEditorScreen(nav, entry.arguments?.getString("id").orEmpty()) }
            composable("beanPage/{id}") { entry ->
                val id = entry.arguments?.getString("id").orEmpty()
                if (!movesNextToList(nav, Routes.BEANS, id)) BeanDetailScreen(nav, id)
            }
            composable("equipment/{id}") { entry -> EquipmentEditorScreen(nav, entry.arguments?.getString("id").orEmpty()) }
        }
    }
    com.brewlog.app.ui.screens.BrewUndoBanner(Modifier.align(androidx.compose.ui.Alignment.BottomCenter).padding(bottom = 84.dp))
    com.brewlog.app.ui.components.SeasonStageOverlay()
    // The guided tour after the setup assistant (or from Gear) sits above everything.
    AppTourOverlay()
    }
}

private val pageSpring = spring(0.86f, 420f, IntOffset.VisibilityThreshold)
private val pageScale = spring<Float>(0.86f, 420f)

/** How many tabs to the right (or left) a switch goes; 0 when it isn't between two tabs. */
private fun tabStep(from: NavBackStackEntry, to: NavBackStackEntry): Int {
    val a = tabs.indexOfFirst { it.route == from.destination.route }
    val b = tabs.indexOfFirst { it.route == to.destination.route }
    return if (a < 0 || b < 0) 0 else (b - a).coerceIn(-1, 1)
}

private fun isBrewing(entry: NavBackStackEntry) = entry.destination.route == Routes.LIVE || entry.destination.route == Routes.WEIGH

/** Bottom-tab navigation that keeps one copy of each tab on the back stack (Brew is always the root). */
fun NavHostController.switchTab(route: String) {
    navigate(route) {
        popUpTo(Routes.BREW) { saveState = true }
        launchSingleTop = true
        restoreState = true
    }
}

package com.brewlog.app.ui.components

import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.VerticalDivider
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.listSaver
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavBackStackEntry
import androidx.navigation.NavHostController

private const val OPENED = "opened"
private const val ARRIVED = "arrived"

/**
 * What is opened from a tab's list. With room for two columns it shows next to the list, otherwise as a page of its own.
 * Folding and unfolding the phone moves it from one to the other.
 */
class Opened(val wide: Boolean, val id: String?, val open: (String) -> Unit)

/** [tab] is the entry of the tab with the list, [page] the route of the page for an id. */
@Composable
fun rememberOpened(nav: NavHostController, tab: NavBackStackEntry, page: (String) -> String): Opened {
    val wide = rememberWindowShape(null) == WindowShape.WIDE
    val saved = tab.savedStateHandle
    val id by saved.getStateFlow<String?>(OPENED, null).collectAsStateWithLifecycle()
    LaunchedEffect(wide) {
        val opened = saved.get<String>(OPENED)
        if (!wide && opened != null) {
            saved[OPENED] = null
            nav.navigate(page(opened))
        }
    }
    return Opened(wide, id) { if (wide) saved[OPENED] = it else nav.navigate(page(it)) }
}

/** A page opened from [tab] before the phone was unfolded moves next to that tab's list. True while it does. */
@Composable
fun movesNextToList(nav: NavHostController, tab: String, id: String): Boolean {
    val wide = rememberWindowShape(null) == WindowShape.WIDE
    val list = remember(nav) { nav.previousBackStackEntry?.takeIf { it.destination.route == tab } }
    if (!wide || list == null) return false
    LaunchedEffect(Unit) {
        list.savedStateHandle[OPENED] = id
        list.savedStateHandle[ARRIVED] = true
        nav.popBackStack()
    }
    return true
}

/** Runs [action] once when a page has moved next to the list of [tab] (see [movesNextToList]), so the tab can make room for it. */
@Composable
fun OnPageArrived(tab: NavBackStackEntry, action: () -> Unit) {
    val arrived by tab.savedStateHandle.getStateFlow(ARRIVED, false).collectAsStateWithLifecycle()
    LaunchedEffect(arrived) {
        if (arrived) {
            tab.savedStateHandle[ARRIVED] = false
            action()
        }
    }
}

/** What shows next to the list while nothing was opened, and what the choice was based on. */
data class ShownUnasked(val basis: String, val id: String?) {
    companion object {
        /**
         * Keeps what is already shown, even if it is no longer the first choice: rating a brew or finishing a bag must
         * not put another one under the finger. Chooses again for a new [basis] or when the item is gone.
         */
        fun next(last: ShownUnasked?, basis: String, choice: String?, exists: (String) -> Boolean): ShownUnasked =
            if (last?.id != null && last.basis == basis && exists(last.id)) last else ShownUnasked(basis, choice)
    }
}

private val shownUnaskedSaver = listSaver<ShownUnasked?, String?>(
    save = { if (it == null) emptyList() else listOf(it.basis, it.id) },
    restore = { ShownUnasked(it[0].orEmpty(), it[1]) },
)

/** The id to show next to the list: the opened one, otherwise [choice], see [ShownUnasked.next]. */
@Composable
fun rememberShownId(opened: Opened, basis: String, choice: String?, exists: (String) -> Boolean): String? {
    var last by rememberSaveable(stateSaver = shownUnaskedSaver) { mutableStateOf<ShownUnasked?>(null) }
    val shown = ShownUnasked.next(last, "${opened.wide} $basis", choice, exists)
    SideEffect { if (last != shown) last = shown }
    return opened.id?.takeIf(exists) ?: shown.id
}

/** The list on the left half, the item with [shownId] on the right one. Just the list when there is nothing to show or no room. */
@Composable
fun ListDetail(opened: Opened, shownId: String?, detail: @Composable (String) -> Unit, list: @Composable () -> Unit) {
    val id = shownId.takeIf { opened.wide }
    Row(Modifier.fillMaxSize()) {
        Box(Modifier.weight(1f).fillMaxHeight()) { list() }
        if (id != null) {
            VerticalDivider(color = MaterialTheme.colorScheme.outlineVariant.copy(alpha = 0.5f))
            Box(Modifier.weight(1f).fillMaxHeight()) { key(id) { detail(id) } }
        }
    }
}

/** Marks the card in the list that is shown next to it. */
@Composable
fun Modifier.openedFrame(isOpened: Boolean): Modifier =
    if (isOpened) border(2.dp, MaterialTheme.colorScheme.primary, RoundedCornerShape(20.dp)) else this

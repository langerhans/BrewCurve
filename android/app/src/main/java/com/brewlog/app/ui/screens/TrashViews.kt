package com.brewlog.app.ui.screens

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import com.brewlog.app.LocalContainer
import com.brewlog.app.domain.DeletedBrew
import com.brewlog.app.domain.Trash
import com.brewlog.app.domain.formatDate
import com.brewlog.app.domain.tr
import com.brewlog.app.ui.components.BrewCard
import kotlinx.coroutines.delay

/** A message with an Undo button at the bottom of the screen. */
@Composable
fun UndoBanner(icon: ImageVector, tint: Color, text: String, modifier: Modifier = Modifier, onUndo: () -> Unit) {
    Surface(modifier.padding(16.dp).fillMaxWidth(), shape = RoundedCornerShape(50), color = MaterialTheme.colorScheme.surfaceVariant, shadowElevation = 6.dp) {
        Row(Modifier.padding(start = 20.dp, end = 8.dp, top = 4.dp, bottom = 4.dp), verticalAlignment = Alignment.CenterVertically) {
            Icon(icon, null, tint = tint, modifier = Modifier.size(20.dp))
            Spacer(Modifier.width(10.dp))
            Text(text, Modifier.weight(1f), fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
            TextButton(onClick = onUndo) { Text(tr("Undo"), fontWeight = FontWeight.Bold) }
        }
    }
}

/** "Everyday 3-Pour deleted · Undo", over every screen. */
@Composable
fun BrewUndoBanner(modifier: Modifier = Modifier) {
    val container = LocalContainer.current
    val repo = container.repository
    val id by repo.justDeleted.collectAsStateWithLifecycle()
    LaunchedEffect(id) {
        val shown = id ?: return@LaunchedEffect
        delay(8000)
        repo.forgetDeleted(shown)
    }
    // Keeps its text while it slides out.
    var name by remember { mutableStateOf("") }
    val data by repo.data.collectAsStateWithLifecycle()
    data.deletedBrews.firstOrNull { it.brew.id == id }?.let { name = it.brew.recipeName }
    AnimatedVisibility(id != null, modifier, enter = slideInVertically { it } + fadeIn(), exit = slideOutVertically { it } + fadeOut()) {
        UndoBanner(Icons.Filled.Delete, Color(0xFFFF3B30), tr("{name} deleted", "name" to name)) {
            id?.let(repo::restoreBrew)
            container.haptics.tap()
        }
    }
}

/** The brews deleted in the last 30 days, to bring back. */
@Composable
fun RecentlyDeletedScreen(nav: NavHostController) {
    val repo = LocalContainer.current.repository
    val data by repo.data.collectAsStateWithLifecycle()
    var forGood by remember { mutableStateOf<DeletedBrew?>(null) }
    BrewScreen(title = tr("Recently deleted"), onBack = { nav.popBackStack() }) { padding ->
        if (data.deletedBrews.isEmpty()) {
            Box(Modifier.padding(padding)) { EmptyState(tr("Nothing deleted"), tr("Brews you delete stay here for {n} days.", "n" to Trash.DAYS), Icons.Filled.Delete) }
            return@BrewScreen
        }
        CardList(padding) {
            items(data.deletedBrews, key = { it.brew.id }) { entry ->
                BrewCard(Modifier.animateItem()) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Column(Modifier.weight(1f)) {
                            Text(entry.brew.recipeName, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, maxLines = 1,
                                overflow = TextOverflow.Ellipsis)
                            data.beans.firstOrNull { it.id == entry.brew.beanId }?.let {
                                Text(it.displayName, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 1, overflow = TextOverflow.Ellipsis)
                            }
                            val left = entry.daysLeft(System.currentTimeMillis())
                            Text("${formatDate(entry.brew.date, withTime = true)} · " + tr(if (left == 1) "{n} day left" else "{n} days left", "n" to left),
                                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        FilledTonalButton(onClick = { repo.restoreBrew(entry.brew.id) }) { Text(tr("Restore")) }
                        IconButton(onClick = { forGood = entry }) {
                            Icon(Icons.Filled.Delete, tr("Delete for good"), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
            }
        }
    }
    forGood?.let { entry ->
        AlertDialog(
            onDismissRequest = { forGood = null },
            title = { Text(tr("Delete for good?")) },
            text = { Text(tr("{name} can't be restored after that.", "name" to entry.brew.recipeName)) },
            confirmButton = { TextButton(onClick = { repo.purgeBrews(listOf(entry.brew.id)); forGood = null }) { Text(tr("Delete"), color = Color(0xFFFF3B30)) } },
            dismissButton = { TextButton(onClick = { forGood = null }) { Text(tr("Cancel")) } },
        )
    }
}

@file:OptIn(ExperimentalMaterial3Api::class)

package com.brewlog.app.ui.components

import androidx.compose.material.icons.filled.AcUnit
import com.brewlog.app.domain.BeanAge
import androidx.compose.material.icons.filled.HourglassBottom
import android.graphics.BitmapFactory
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Eco
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Shuffle
import androidx.compose.material.icons.filled.UnfoldMore
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.graphics.scale
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.brewlog.app.LocalContainer
import com.brewlog.app.analysis.BeanColor
import com.brewlog.app.analysis.DailyBean
import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.grams
import com.brewlog.app.domain.tr
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import java.util.concurrent.ConcurrentHashMap

/** Colors already read from photos; [NONE] = the photo has no real color. */
private val photoColors = ConcurrentHashMap<String, Int>()
private const val NONE = -1

/** The strongest color of the bag's photo, else the one of the drawn bag (by process). */
@Composable
fun rememberBeanColor(bean: Bean): Color {
    val repo = LocalContainer.current.repository
    val version by repo.photoVersion.collectAsStateWithLifecycle()
    val key = "${bean.id}#$version"
    val found by produceState(photoColors[key], key) {
        value = photoColors[key] ?: withContext(Dispatchers.Default) {
            val bytes = repo.beanPhoto(bean.id) ?: return@withContext NONE
            val photo = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, BitmapFactory.Options().apply { inSampleSize = 4 })
                ?: return@withContext NONE
            val small = photo.scale(40, 40)
            val pixels = IntArray(40 * 40).also { small.getPixels(it, 0, 40, 0, 0, 40, 40) }
            BeanColor.prominent(pixels, 40, 40) ?: NONE
        }.also { photoColors[key] = it }
    }
    return found?.takeIf { it != NONE }?.let { Color(0xFF000000 or it.toLong()) } ?: bean.process.tint
}

/** A row in the bag's color: a stripe at the edge and a light wash. null = the plain surface. */
fun Modifier.beanWash(color: Color?): Modifier = if (color == null) this else drawBehind {
    drawRect(Brush.horizontalGradient(listOf(color.copy(alpha = 0.26f), color.copy(alpha = 0.05f))))
    drawRect(color, size = Size(4.dp.toPx(), size.height))
}

/** "Beans", with the chosen coffee and its roaster. A tap opens the shelf. [suggestEspresso]: says what fits today; null = no suggestions. */
@Composable
fun BeanPickerRow(beans: List<Bean>, selectedId: String?, suggestEspresso: Boolean? = null, onSelect: (String?) -> Unit) {
    var open by remember { mutableStateOf(false) }
    val bean = beans.firstOrNull { it.id == selectedId }
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        IconTile(Icons.Filled.Eco)
        Spacer(Modifier.width(10.dp))
        Text(tr("Beans"))
        Spacer(Modifier.width(12.dp))
        Row(
            Modifier.weight(1f).clip(RoundedCornerShape(8.dp)).clickable(onClickLabel = tr("Choose beans")) { open = true }.padding(vertical = 6.dp, horizontal = 4.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.End,
        ) {
            Column(Modifier.weight(1f, fill = false), horizontalAlignment = Alignment.End) {
                Text(bean?.name ?: tr("None"), color = MaterialTheme.colorScheme.primary, fontWeight = FontWeight.Medium,
                    style = MaterialTheme.typography.bodyMedium, maxLines = 1, overflow = TextOverflow.Ellipsis)
                if (bean != null && bean.roaster.isNotEmpty()) {
                    Text(bean.roaster, color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.labelMedium,
                        maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            Icon(Icons.Filled.UnfoldMore, null, Modifier.size(16.dp), tint = MaterialTheme.colorScheme.primary)
        }
    }
    if (open) BeanSheet(beans, selectedId, suggestEspresso, onClose = { open = false }) { onSelect(it); open = false }
}

/**
 * The shelf to choose from: each bag with its picture, roaster, age and what's left, in its own color. What fits today
 * comes first with the reason, then the coffee brewed last.
 */
@Composable
private fun BeanSheet(beans: List<Bean>, selectedId: String?, suggestEspresso: Boolean?, onClose: () -> Unit, onSelect: (String?) -> Unit) {
    val container = LocalContainer.current
    val brews = container.repository.data.collectAsStateWithLifecycle().value.brews
    val picks = remember(beans, brews, suggestEspresso) {
        if (suggestEspresso != null && container.settings.current.dailyBean) DailyBean.picks(beans, brews, suggestEspresso) else emptyList()
    }
    var search by remember { mutableStateOf("") }
    val lastUsed = remember(brews) { brews.groupBy { it.beanId }.mapValues { (_, list) -> list.maxOf { it.date } } }
    val sorted = beans
        .filter { search.isBlank() || "${it.name} ${it.roaster} ${it.origin}".contains(search.trim(), ignoreCase = true) }
        .sortedByDescending { lastUsed[it.id] ?: it.createdAt }
    val today = if (search.isBlank()) picks.firstOrNull()?.bean else null
    // What is ready next comes first.
    val waiting = sorted.filter { it.isResting }.sortedByDescending { it.daysOffRoast() }
    val ready = sorted.filter { it.id != today?.id && !it.isResting }
    ModalBottomSheet(onDismissRequest = onClose) {
        LazyColumn(contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 32.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
            item { Text(tr("Choose beans"), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold) }
            if (beans.isEmpty()) item {
                Text(tr("The shelf is empty. Add your coffee with the plus next to Beans."), color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            if (beans.size > 8) item {
                OutlinedTextField(search, { search = it.take(80) }, Modifier.fillMaxWidth(), singleLine = true,
                    placeholder = { Text(tr("Name, roaster, origin")) }, leadingIcon = { Icon(Icons.Filled.Search, null) })
            }
            if (today != null) {
                item { SheetHeading(tr("For today")) }
                item(key = "today") { BeanOption(today, today.id == selectedId, picks.first().reasons) { onSelect(today.id) } }
            }
            if (ready.isNotEmpty() && (today != null || waiting.isNotEmpty())) item { SheetHeading(tr("On the shelf")) }
            items(ready, key = { it.id }) { bean ->
                BeanOption(bean, bean.id == selectedId, picks.firstOrNull { it.bean.id == bean.id }?.reasons) { onSelect(bean.id) }
            }
            if (waiting.isNotEmpty()) item { SheetHeading(tr("Still resting")) }
            items(waiting, key = { it.id }) { bean -> BeanOption(bean, bean.id == selectedId, null) { onSelect(bean.id) } }
            if (selectedId != null && search.isBlank()) item {
                TextButton(onClick = { onSelect(null) }, modifier = Modifier.fillMaxWidth()) { Text(tr("Brew without beans")) }
            }
        }
    }
}

private val Bean.isResting: Boolean get() = daysOffRoast()?.let { BeanAge.phase(it) == BeanAge.Phase.RESTING } ?: false

@Composable
private fun SheetHeading(text: String) {
    Text(text, style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.onSurfaceVariant)
}

@Composable
private fun BeanOption(bean: Bean, selected: Boolean, reasons: List<String>?, onClick: () -> Unit) {
    val color = rememberBeanColor(bean)
    Row(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(MaterialTheme.colorScheme.surface).beanWash(color)
            .clickable(onClick = onClick).padding(start = 16.dp, end = 12.dp, top = 12.dp, bottom = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        BeanPicture(bean.id, bean.roastLevel, bean.process, Modifier.size(64.dp).clip(RoundedCornerShape(16.dp)), size = 64.dp)
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(bean.name, fontWeight = FontWeight.Bold, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(listOf(bean.roaster.ifEmpty { bean.origin }, bean.roastLevel.displayName).filter { it.isNotEmpty() }.joinToString(" · "),
                style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (bean.isResting) Icon(Icons.Filled.HourglassBottom, null, Modifier.padding(end = 4.dp).size(13.dp), tint = Palette.honey)
                if (bean.isFrozen) Icon(Icons.Filled.AcUnit, null, Modifier.padding(end = 4.dp).size(13.dp), tint = Palette.sky)
                Text(listOfNotNull(bean.ageText, tr("{amount} left", "amount" to bean.remaining.grams())).joinToString(" · "),
                    style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            RemainingBar(bean.remaining, bean.bagWeight)
            if (reasons != null) {
                Row(Modifier.padding(top = 3.dp)) {
                    Icon(Icons.Filled.AutoAwesome, null, Modifier.size(15.dp), tint = color)
                    Spacer(Modifier.width(5.dp))
                    Text(reasons.joinToString(". "), style = MaterialTheme.typography.bodySmall)
                }
            }
        }
        if (selected) Icon(Icons.Filled.CheckCircle, tr("Selected"), Modifier.padding(start = 8.dp).size(24.dp), tint = color)
    }
}

/**
 * Suggests a bag for today on the Brew tab and says why: ready to drink, a change, almost empty … Gone once taken or
 * dismissed, until the next cup or the next day.
 */
@Composable
fun DailyBeanCard(picks: List<DailyBean.Pick>, onPick: (Bean) -> Unit, onDismiss: () -> Unit) {
    var index by remember { mutableIntStateOf(0) }
    val pick = picks[index % picks.size]
    Column(
        Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(MaterialTheme.colorScheme.surface)
            .beanWash(rememberBeanColor(pick.bean)).padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row {
            BeanPicture(pick.bean.id, pick.bean.roastLevel, pick.bean.process, Modifier.size(60.dp).clip(RoundedCornerShape(15.dp)), size = 60.dp)
            Spacer(Modifier.width(12.dp))
            Column(Modifier.weight(1f)) {
                Text(tr("For today"), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                Text(pick.bean.name, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(pick.reasons.joinToString(". ") + ".", style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Box { IconButton(onClick = onDismiss) { Icon(Icons.Filled.Close, tr("No suggestion now"), Modifier.size(20.dp)) } }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Button(onClick = { onPick(pick.bean) }, modifier = Modifier.weight(1f)) { Text(tr("Use these beans")) }
            if (picks.size > 1) FilledTonalButton(onClick = { index += 1 }) {
                Icon(Icons.Filled.Shuffle, null, Modifier.size(18.dp))
                Spacer(Modifier.width(6.dp))
                Text(tr("Another"))
            }
        }
    }
}

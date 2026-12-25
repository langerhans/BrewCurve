@file:OptIn(ExperimentalMaterial3Api::class, ExperimentalLayoutApi::class)

package com.brewlog.app.ui.screens

import androidx.activity.compose.BackHandler
import com.brewlog.app.ui.components.ListDetail
import com.brewlog.app.ui.components.openedFrame
import com.brewlog.app.ui.components.rememberOpened
import com.brewlog.app.ui.components.rememberShownId
import com.brewlog.app.ui.components.iceFrame
import androidx.compose.material.icons.filled.AcUnit
import com.brewlog.app.ui.components.RestLine
import com.brewlog.app.domain.BeanAge
import androidx.compose.material.icons.filled.HourglassBottom
import com.brewlog.app.ui.components.BeanPicture
import com.brewlog.app.ui.components.RemainingBar
import com.brewlog.app.ui.components.Palette
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.foundation.clickable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.rotate
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.DropdownMenu
import androidx.compose.material.icons.filled.ArrowDropDown
import com.brewlog.app.domain.RoasterSuggestions
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.foundation.combinedClickable
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.ui.draw.clip
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material.icons.filled.CheckCircleOutline
import androidx.compose.material.icons.automirrored.filled.Undo
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Eco
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.DatePickerState
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavBackStackEntry
import androidx.navigation.NavHostController
import com.brewlog.app.Features
import com.brewlog.app.LocalContainer
import com.brewlog.app.domain.Bean
import com.brewlog.app.domain.InputLimits
import com.brewlog.app.domain.currencySymbol
import com.brewlog.app.domain.PickerDate
import com.brewlog.app.domain.ProcessMethod
import com.brewlog.app.domain.RoastLevel
import com.brewlog.app.domain.clamped
import com.brewlog.app.domain.formatDate
import com.brewlog.app.domain.grams
import com.brewlog.app.domain.mmss
import com.brewlog.app.domain.sanitized
import com.brewlog.app.domain.num
import com.brewlog.app.domain.tr
import com.brewlog.app.domain.appLocale
import com.brewlog.app.ui.Routes
import com.brewlog.app.ui.components.BrewCard
import com.brewlog.app.ui.components.PillChip
import com.brewlog.app.ui.components.SectionHeader
import com.brewlog.app.ui.components.BeanVerdictChips
import com.brewlog.app.ui.components.BeanVerdictIcons
import com.brewlog.app.ui.components.StarsLabel
import com.brewlog.app.ui.theme.WarnOrange
import kotlinx.coroutines.launch
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.size

@Composable
fun BeanListScreen(nav: NavHostController, tab: NavBackStackEntry) {
    val data by LocalContainer.current.repository.data.collectAsStateWithLifecycle()
    val beans = data.beans.sortedByDescending { it.createdAt }
    // Tiles (two columns, more beans at once) or the list with swipe actions; remembered on this device.
    val prefs = androidx.compose.ui.platform.LocalContext.current.getSharedPreferences("ui", android.content.Context.MODE_PRIVATE)
    var asTiles by remember { mutableStateOf(prefs.getBoolean("beansAsTiles", true)) }
    // Finished beans can be folded away; remembered too.
    var folded by remember { mutableStateOf(prefs.getBoolean("finishedFolded", false)) }
    val fold = {
        folded = !folded
        prefs.edit().putBoolean("finishedFolded", folded).apply()
    }
    val opened = rememberOpened(nav, tab) { Routes.beanPage(it) }
    // Nothing opened yet: the beans chosen for the next brew.
    val setup = LocalContainer.current.activeSetup
    val choice = (beans.firstOrNull { it.id == setup.beanId } ?: beans.firstOrNull { !it.isArchived } ?: beans.firstOrNull())?.id
    val shownId = rememberShownId(opened, "${beans.firstOrNull()?.id} ${setup.beanId}", choice) { id -> beans.any { it.id == id } }
    fun frame(bean: Bean) = opened.wide && bean.id == shownId
    ListDetail(opened, shownId, detail = { BeanDetailScreen(nav, it, inPane = true) }) {
    BrewScreen(
        title = tr("Beans"),
        seasonal = true,
        actions = {
            IconButton(onClick = {
                asTiles = !asTiles
                prefs.edit().putBoolean("beansAsTiles", asTiles).apply()
            }) {
                Icon(if (asTiles) Icons.AutoMirrored.Filled.List else Icons.Filled.GridView,
                    contentDescription = if (asTiles) tr("Show as list") else tr("Show as tiles"))
            }
            IconButton(onClick = { nav.navigate(Routes.bean(Routes.NEW)) }) { Icon(Icons.Filled.Add, contentDescription = tr("Add beans")) }
        },
    ) { padding ->
        if (beans.isEmpty()) {
            Box(Modifier.padding(padding)) {
                EmptyState(tr("The shelf is empty"), tr("Add the coffees you're brewing to track freshness, remaining weight and the best grind for each."),
                    Icons.Filled.Eco) { Button(onClick = { nav.navigate(Routes.bean(Routes.NEW)) }) { Text(tr("Add beans")) } }
            }
            return@BrewScreen
        }
        val active = beans.filter { !it.isArchived }
        val archived = beans.filter { it.isArchived }
        val container = LocalContainer.current
        // The bean just marked finished by a swipe, with what it had left, for the Undo banner.
        var undo by remember { mutableStateOf<Pair<Bean, Double>?>(null) }
        LaunchedEffect(undo) {
            if (undo != null) {
                kotlinx.coroutines.delay(5000)
                undo = null
            }
        }
        fun finish(bean: Bean) {
            undo = bean to bean.remaining
            container.repository.upsertBean(bean.copy(remaining = 0.0, isArchived = true))
            container.updateWidgets()
            container.haptics.tap()
        }
        fun restore(bean: Bean) {
            container.repository.upsertBean(bean.copy(isArchived = false))
            container.updateWidgets()
            container.haptics.tap()
        }
        Box(Modifier.fillMaxSize()) {
            CardList(padding) {
                if (asTiles) {
                    listOf(false to active, true to archived).filter { it.second.isNotEmpty() }.forEach { (finished, list) ->
                        item(key = "h-$finished") { ShelfHeader(tr(if (finished) "Finished" else "On the shelf"), list.size, folded.takeIf { finished }, fold) }
                        if (finished && folded) return@forEach
                        items(list.chunked(2), key = { row -> "t-" + row.first().id }) { row ->
                            Row(Modifier.animateItem(), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                row.forEach { bean ->
                                    BeanTile(bean, data.brews.filter { it.beanId == bean.id }.map { it.score }, Modifier.weight(1f).openedFrame(frame(bean)),
                                        onClick = { opened.open(bean.id) },
                                        onToggleFinished = { if (bean.isArchived) restore(bean) else finish(bean) })
                                }
                                if (row.size == 1) Spacer(Modifier.weight(1f))
                            }
                        }
                    }
                    return@CardList
                }
                if (active.isNotEmpty()) {
                    item { ShelfHeader(tr("On the shelf"), active.size, null, fold) }
                    items(active, key = { it.id }) { bean ->
                        SwipeRight(tr("Finished"), Icons.Filled.CheckCircleOutline, com.brewlog.app.ui.theme.GoodGreen, onSwipe = { finish(bean) }) {
                            BeanRow(bean, data.brews.filter { it.beanId == bean.id }.map { it.score }, Modifier.openedFrame(frame(bean))) { opened.open(bean.id) }
                        }
                    }
                }
                if (archived.isNotEmpty()) {
                    item { ShelfHeader(tr("Finished"), archived.size, folded, fold) }
                    if (!folded) items(archived, key = { it.id }) { bean ->
                        SwipeRight(tr("Restore"), Icons.AutoMirrored.Filled.Undo, MaterialTheme.colorScheme.primary, onSwipe = { restore(bean) }) {
                            BeanRow(bean, data.brews.filter { it.beanId == bean.id }.map { it.score }, Modifier.openedFrame(frame(bean))) { opened.open(bean.id) }
                        }
                    }
                }
            }
            undo?.let { (bean, remaining) ->
                UndoBanner(Icons.Filled.CheckCircleOutline, com.brewlog.app.ui.theme.GoodGreen, tr("{name} finished", "name" to bean.name),
                    Modifier.align(Alignment.BottomCenter).padding(padding)) {
                    val current = container.repository.data.value.beans.firstOrNull { it.id == bean.id } ?: bean
                    container.repository.upsertBean(current.copy(remaining = remaining, isArchived = false))
                    container.updateWidgets()
                    undo = null
                }
            }
        }
    }
    }
}

/** "Finished 12 ⌄": the section with its count; [folded] (null = can't be folded) turns the arrow, a tap folds it. */
@Composable
private fun ShelfHeader(title: String, count: Int, folded: Boolean?, onFold: () -> Unit) {
    val turn by androidx.compose.animation.core.animateFloatAsState(if (folded == true) -90f else 0f, label = "fold")
    Row(
        if (folded == null) Modifier else Modifier.clip(RoundedCornerShape(12.dp))
            .clickable(onClickLabel = if (folded) tr("Show finished beans") else tr("Hide finished beans"), onClick = onFold).padding(vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.weight(1f)) {
            SectionHeader(title, "$count", if (folded == null) Icons.Filled.Eco else Icons.Filled.CheckCircleOutline, if (folded == null) null else Palette.slate)
        }
        if (folded != null) Icon(Icons.Filled.ExpandMore, null, Modifier.rotate(turn), tint = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

/** A row that does one thing when swiped to the right (the bean list's Finished / Restore). */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SwipeRight(label: String, icon: androidx.compose.ui.graphics.vector.ImageVector, color: androidx.compose.ui.graphics.Color,
                       onSwipe: () -> Unit, content: @Composable () -> Unit) {
    val state = rememberSwipeToDismissBoxState(confirmValueChange = { value ->
        if (value == SwipeToDismissBoxValue.StartToEnd) onSwipe()
        false // The row stays; the list moves the bean to its new section.
    })
    SwipeToDismissBox(
        state = state,
        enableDismissFromEndToStart = false,
        backgroundContent = {
            Row(
                Modifier.fillMaxSize().clip(RoundedCornerShape(20.dp)).background(color).padding(horizontal = 20.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(icon, null, tint = androidx.compose.ui.graphics.Color.White)
                Spacer(Modifier.width(8.dp))
                Text(label, color = androidx.compose.ui.graphics.Color.White, fontWeight = FontWeight.SemiBold)
            }
        },
    ) { content() }
}

/** A finished bean: the average rating of its rated brews instead of age and what's left. */
@Composable
internal fun BeanRatingLine(ratings: List<Double>) {
    val rated = ratings.filter { it > 0 }
    val count = ratings.size
    Row(verticalAlignment = Alignment.CenterVertically) {
        if (rated.isEmpty()) {
            Text(tr("Not rated"), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        } else {
            val average = rated.average()
            StarsLabel(com.brewlog.app.domain.StarScore.snapped(average))
            Spacer(Modifier.width(6.dp))
            Text(num(String.format(java.util.Locale.US, "%.1f", average)), style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold)
        }
        Spacer(Modifier.width(6.dp))
        Text("· " + tr(if (count == 1) "{n} brew" else "{n} brews", "n" to count), style = MaterialTheme.typography.labelMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
    }
}

/** A bean as a small tile. Tap opens it, long press offers Finished (or Restore). */
@OptIn(androidx.compose.foundation.ExperimentalFoundationApi::class)
@Composable
private fun BeanTile(bean: Bean, ratings: List<Double>, modifier: Modifier, onClick: () -> Unit, onToggleFinished: () -> Unit) {
    var menu by remember { mutableStateOf(false) }
    Box(modifier) {
        Column(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(20.dp)).background(MaterialTheme.colorScheme.surface)
                .combinedClickable(onClick = onClick, onLongClick = { menu = true })
                .then(if (bean.isFrozen && !bean.isArchived) Modifier.iceFrame() else Modifier),
        ) {
            Box {
                BeanPicture(bean.id, bean.roastLevel, bean.process, Modifier.fillMaxWidth().height(128.dp).alpha(if (bean.isArchived) 0.7f else 1f), size = 200.dp)
                if (bean.verdict == com.brewlog.app.domain.BeanVerdict.STANDOUT ||
                    (bean.buyAgain != null && bean.buyAgain != com.brewlog.app.domain.BuyAgain.MAYBE)) {
                    Box(Modifier.align(Alignment.TopEnd).padding(8.dp).clip(CircleShape)
                        .background(MaterialTheme.colorScheme.surface.copy(alpha = 0.85f)).padding(horizontal = 8.dp, vertical = 5.dp)) { BeanVerdictIcons(bean) }
                }
                val days = bean.daysOffRoast()
                if (!bean.isArchived && (days != null || bean.isFrozen)) {
                    val phase = days?.let(BeanAge::phase)
                    Row(Modifier.align(Alignment.BottomStart).padding(8.dp).clip(CircleShape)
                        .background(MaterialTheme.colorScheme.surface.copy(alpha = 0.85f)).padding(horizontal = 8.dp, vertical = 4.dp),
                        verticalAlignment = Alignment.CenterVertically) {
                        if (phase == BeanAge.Phase.RESTING) {
                            Icon(Icons.Filled.HourglassBottom, null, Modifier.padding(end = 4.dp).size(13.dp), tint = Palette.honey)
                        }
                        if (bean.isFrozen) Icon(Icons.Filled.AcUnit, null, Modifier.padding(end = 4.dp).size(13.dp), tint = Palette.sky)
                        Text(days?.let(BeanAge::short) ?: tr("Frozen"), style = MaterialTheme.typography.labelSmall, fontWeight = FontWeight.Bold,
                            color = if (phase == BeanAge.Phase.OLD) WarnOrange else MaterialTheme.colorScheme.onSurface)
                    }
                }
            }
            Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(5.dp)) {
                Text(bean.name, style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.Bold, maxLines = 2, minLines = 2,
                    overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
                Text(bean.roaster.ifEmpty { bean.origin }, style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
                if (bean.isArchived) {
                    BeanRatingLine(ratings)
                } else {
                    Row {
                        Text(tr("{amount} left", "amount" to bean.remaining.grams()), Modifier.weight(1f), style = MaterialTheme.typography.labelMedium, maxLines = 1)
                        Text(bean.roastLevel.displayName, style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 1)
                    }
                    RemainingBar(bean.remaining, bean.bagWeight)
                }
            }
        }
        androidx.compose.material3.DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
            androidx.compose.material3.DropdownMenuItem(
                text = { Text(if (bean.isArchived) tr("Restore") else tr("Finished")) },
                leadingIcon = { Icon(if (bean.isArchived) Icons.AutoMirrored.Filled.Undo else Icons.Filled.CheckCircleOutline, null) },
                onClick = { menu = false; onToggleFinished() },
            )
        }
    }
}

@Composable
private fun BeanRow(bean: Bean, ratings: List<Double>, modifier: Modifier = Modifier, onClick: () -> Unit) {
    val brewCount = ratings.size
    BrewCard(modifier.then(if (bean.isFrozen && !bean.isArchived) Modifier.clip(RoundedCornerShape(20.dp)).iceFrame() else Modifier), onClick = onClick) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            com.brewlog.app.ui.components.BeanThumbnail(bean.id, bean.roastLevel, size = 64.dp, zoomable = true)
            Spacer(Modifier.width(12.dp))
            Text(bean.name, Modifier.weight(1f), style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
            BeanVerdictIcons(bean)
            Spacer(Modifier.width(6.dp))
            Text(bean.roastLevel.displayName, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        val origin = listOf(bean.roaster, bean.origin).filter { it.isNotEmpty() }.joinToString(" · ")
        if (origin.isNotEmpty()) Text(origin, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        val days = bean.daysOffRoast()
        if (bean.isArchived) BeanRatingLine(ratings) else Text(
            listOfNotNull(bean.ageText, tr("{amount} left", "amount" to bean.remaining.grams()), tr(if (brewCount == 1) "{n} brew" else "{n} brews", "n" to brewCount)).joinToString(" · "),
            style = MaterialTheme.typography.bodySmall,
            color = if (days != null && BeanAge.phase(days) == BeanAge.Phase.OLD) WarnOrange else MaterialTheme.colorScheme.onSurfaceVariant,
        )
        if (bean.bagWeight > 0 && !bean.isArchived) {
            Spacer(Modifier.height(6.dp))
            RemainingBar(bean.remaining, bean.bagWeight)
        }
    }
}

/** Create or edit beans. Edits stay local until Save. */
@Composable
fun BeanEditorScreen(nav: NavHostController, beanId: String) {
    val container = LocalContainer.current
    val data by container.repository.data.collectAsStateWithLifecycle()
    val existing = rememberOpened(beanId) { container.repository.data.value.beans.firstOrNull { it.id == beanId } }
    val isNew = existing == null
    var name by rememberSaveable { mutableStateOf(existing?.name ?: "") }
    var roaster by rememberSaveable { mutableStateOf(existing?.roaster ?: "") }
    var origin by rememberSaveable { mutableStateOf(existing?.origin ?: "") }
    var varietal by rememberSaveable { mutableStateOf(existing?.varietal ?: "") }
    var process by rememberSaveable { mutableStateOf(existing?.process ?: ProcessMethod.WASHED) }
    var roastLevel by rememberSaveable { mutableStateOf(existing?.roastLevel ?: RoastLevel.LIGHT) }
    var roastDate by rememberSaveable { mutableStateOf(existing?.roastDate) }
    var tastingNotes by rememberSaveable { mutableStateOf(existing?.tastingNotes ?: "") }
    var notes by rememberSaveable { mutableStateOf(existing?.notes ?: "") }
    var bagWeight by rememberSaveable { mutableStateOf<Double?>(existing?.bagWeight ?: 250.0) }
    var remaining by rememberSaveable { mutableStateOf<Double?>(existing?.remaining ?: 250.0) }
    var price by rememberSaveable { mutableStateOf(existing?.price) }
    var archived by rememberSaveable { mutableStateOf(existing?.isArchived ?: false) }
    var frozen by rememberSaveable { mutableStateOf(existing?.isFrozen ?: false) }
    var verdict by rememberSaveable { mutableStateOf(existing?.verdict) }
    var buyAgain by rememberSaveable { mutableStateOf(existing?.buyAgain) }
    var showDatePicker by remember { mutableStateOf(false) }
    var confirmDelete by remember { mutableStateOf(false) }
    // The photo is kept here until Save (a new bean gets its id on save).
    // Saved is only the name of its draft file: the picture is too big for the saved state.
    val context = androidx.compose.ui.platform.LocalContext.current
    val drafts = remember { com.brewlog.app.tools.PhotoDrafts(java.io.File(context.cacheDir, "photos")) }
    var photoChanged by rememberSaveable { mutableStateOf(false) }
    var photoDraft by rememberSaveable { mutableStateOf<String?>(null) }
    var photo by remember {
        val stored = existing?.let { container.repository.beanPhoto(it.id) }
        mutableStateOf(if (photoChanged) drafts.restore(photoDraft, stored) else stored)
    }

    fun changePhoto(bytes: ByteArray?) {
        photo = bytes
        photoChanged = true
        photoDraft = drafts.replace(photoDraft, bytes)
    }

    /** Without saving: a picked photo isn't needed any more. */
    fun leave() {
        drafts.replace(photoDraft, null)
        nav.popBackStack()
    }
    BackHandler(enabled = photoDraft != null, onBack = ::leave)

    fun save() {
        val base = existing ?: Bean()
        val bean = base.copy(
            name = name.sanitized(InputLimits.MAX_NAME_LENGTH),
            roaster = roaster.sanitized(InputLimits.MAX_NAME_LENGTH),
            origin = origin.sanitized(InputLimits.MAX_NAME_LENGTH),
            varietal = varietal.sanitized(InputLimits.MAX_NAME_LENGTH),
            process = process,
            roastLevel = roastLevel,
            roastDate = roastDate?.coerceAtMost(System.currentTimeMillis()),
            tastingNotes = tastingNotes.sanitized(InputLimits.MAX_LONG_TEXT),
            notes = notes.sanitized(InputLimits.MAX_LONG_TEXT),
            bagWeight = (bagWeight ?: 0.0).clamped(0.0, InputLimits.MAX_BAG_WEIGHT),
            remaining = (remaining ?: 0.0).clamped(0.0, InputLimits.MAX_BAG_WEIGHT),
            price = price?.clamped(0.0, InputLimits.MAX_PRICE)?.takeIf { it > 0 },
            isArchived = archived,
            frozenAt = if (frozen) base.frozenAt ?: System.currentTimeMillis() else null,
            verdict = verdict,
            buyAgain = buyAgain,
        )
        // A brew may have used some of the beans since the editor was opened.
        val current = container.repository.data.value.beans.firstOrNull { it.id == bean.id }
        container.repository.upsertBean(mergeEdits(existing, bean, current))
        if (photoChanged) container.repository.setBeanPhoto(bean.id, photo)
        drafts.replace(photoDraft, null)
        container.updateWidgets()
        if (isNew) container.activeSetup.beanId = bean.id
        nav.popBackStack()
    }

    BrewScreen(
        title = if (isNew) tr("New beans") else tr("Edit beans"),
        onBack = ::leave,
        actions = {
            if (!isNew && Features.askAi) IconButton(onClick = { nav.navigate(Routes.beanAdvice(beanId)) }) { Icon(Icons.Filled.AutoAwesome, contentDescription = tr("Ask Claude how to brew it")) }
            if (!isNew) IconButton(onClick = { confirmDelete = true }) { Icon(Icons.Filled.Delete, contentDescription = tr("Delete")) }
            // One tap when the bag is empty: remaining 0, archived, saved. On a finished bean it brings it back.
            if (!isNew) IconButton(
                onClick = {
                    if (archived) archived = false else { remaining = 0.0; archived = true }
                    container.haptics.tap()
                    save()
                },
                enabled = name.sanitized(InputLimits.MAX_NAME_LENGTH).isNotEmpty(),
            ) {
                Icon(
                    if (archived) Icons.AutoMirrored.Filled.Undo else Icons.Filled.CheckCircleOutline,
                    contentDescription = if (archived) tr("Restore beans") else tr("Finished: bag empty, archive"),
                )
            }
            TextButton(onClick = ::save, enabled = name.sanitized(InputLimits.MAX_NAME_LENGTH).isNotEmpty()) { Text(tr("Save"), fontWeight = FontWeight.SemiBold) }
        },
    ) { padding ->
        CardList(padding) {
            item {
                BeanPhotoCard(photo, roastLevel, onChange = ::changePhoto) { scan ->
                    // Only empty fields are filled; the user checks them afterwards.
                    if (name.isBlank()) scan.name?.let { name = it }
                    if (roaster.isBlank()) scan.roaster?.let { roaster = it }
                    if (origin.isBlank()) scan.origin?.let { origin = it }
                    if (varietal.isBlank()) scan.varietal?.let { varietal = it }
                    if (tastingNotes.isBlank()) scan.tastingNotes?.let { tastingNotes = it }
                    scan.process?.let { process = it }
                    scan.roastLevel?.let { roastLevel = it }
                    scan.roastDate?.let { roastDate = it }
                    if (isNew) scan.bagWeight?.let { bagWeight = it; remaining = it }
                }
            }
            item {
                SectionHeader(tr("Coffee"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    OutlinedTextField(name, { name = it.take(80) }, label = { Text(tr("Name (e.g. Ethiopia Guji)")) }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    RoasterField(roaster, RoasterSuggestions.all(data.beans.map { it.roaster })) { roaster = it.take(80) }
                    OutlinedTextField(origin, { origin = it.take(80) }, label = { Text(tr("Origin")) }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(varietal, { varietal = it.take(80) }, label = { Text(tr("Varietal")) }, singleLine = true, modifier = Modifier.fillMaxWidth())
                    Spacer(Modifier.height(10.dp))
                    Text(tr("Process"), style = MaterialTheme.typography.labelLarge)
                    Spacer(Modifier.height(6.dp))
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        ProcessMethod.entries.forEach { p -> PillChip(p.displayName, process == p) { process = p } }
                    }
                }
            }
            item {
                SectionHeader(tr("Roast"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        RoastLevel.entries.forEach { level -> PillChip(level.displayName, roastLevel == level) { roastLevel = level } }
                    }
                    Spacer(Modifier.height(10.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(tr("Roasted on"), Modifier.weight(1f))
                        OutlinedButton(onClick = { showDatePicker = true }) { Text(roastDate?.let { formatDate(it) } ?: tr("Set date")) }
                        if (roastDate != null) TextButton(onClick = { roastDate = null }) { Text(tr("Clear")) }
                    }
                    roastDate?.takeIf { !archived && !frozen }?.let { RestLine(it, Modifier.padding(vertical = 8.dp)) }
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Filled.AcUnit, null, Modifier.size(18.dp), tint = Palette.sky)
                        Spacer(Modifier.width(8.dp))
                        Text(tr("Frozen"), Modifier.weight(1f))
                        Switch(checked = frozen, onCheckedChange = { frozen = it })
                    }
                    if (frozen) {
                        Text(tr("Frozen beans hardly age, so the roast date doesn't count."), Modifier.padding(bottom = 8.dp),
                            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    Text(tr("Roast level and age are used in the analysis. Light roasts need hotter water, beans that haven't rested extract unevenly, and old beans taste flat."),
                        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
            item {
                SectionHeader(tr("Bag"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        NumberField(tr("Bag weight g"), bagWeight, { bagWeight = it }, Modifier.weight(1f), 0.0..10_000.0, decimals = 0)
                        NumberField(tr("Remaining g"), remaining, { remaining = it }, Modifier.weight(1f), 0.0..10_000.0, decimals = 0)
                    }
                    NumberField(listOf(tr("Price of the bag"), currencySymbol()).filter { it.isNotEmpty() }.joinToString(" "), price, { price = it },
                        Modifier.fillMaxWidth(), 0.0..InputLimits.MAX_PRICE, decimals = 2)
                    Spacer(Modifier.height(8.dp))
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(tr("Finished / archived"), Modifier.weight(1f))
                        Switch(checked = archived, onCheckedChange = { archived = it })
                    }
                }
            }
            if (!isNew) {
                item {
                    SectionHeader(tr("Your verdict"))
                    Spacer(Modifier.height(8.dp))
                    BrewCard { BeanVerdictChips(verdict, buyAgain, onVerdict = { verdict = it }, onBuyAgain = { buyAgain = it }) }
                }
            }
            item {
                SectionHeader(tr("Notes"))
                Spacer(Modifier.height(8.dp))
                BrewCard {
                    OutlinedTextField(tastingNotes, { tastingNotes = it.take(2000) }, label = { Text(tr("Tasting notes from the roaster")) }, modifier = Modifier.fillMaxWidth())
                    OutlinedTextField(notes, { notes = it.take(2000) }, label = { Text(tr("Your notes")) }, minLines = 2, modifier = Modifier.fillMaxWidth())
                }
            }
            val brews = data.brews.filter { it.beanId == beanId }.sortedByDescending { it.date }
            if (!isNew && brews.isNotEmpty()) {
                item {
                    SectionHeader(tr("Grind log"))
                    Spacer(Modifier.height(8.dp))
                    BrewCard {
                        brews.forEachIndexed { index, brew ->
                            if (index > 0) HorizontalDivider(Modifier.padding(vertical = 6.dp))
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Column(Modifier.weight(1f)) {
                                    Text(brew.recipeName, fontWeight = FontWeight.SemiBold)
                                    Text("${formatDate(brew.date)} · ${brew.totalTime.mmss()}", style = MaterialTheme.typography.bodySmall,
                                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                                Column(horizontalAlignment = Alignment.End) {
                                    Text(brew.grindDisplay.ifEmpty { "–" })
                                    if (brew.rating > 0) StarsLabel(brew.score)
                                }
                            }
                        }
                        Text(tr("Your brews of this bean, so you can see which grind worked best."), style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 8.dp))
                    }
                }
            }
        }
    }

    if (showDatePicker) {
        val state = remember { DatePickerState(appLocale(), initialSelectedDateMillis = PickerDate.toPicker(roastDate ?: System.currentTimeMillis())) }
        DatePickerDialog(
            onDismissRequest = { showDatePicker = false },
            confirmButton = {
                TextButton(onClick = { roastDate = state.selectedDateMillis?.let { PickerDate.fromPicker(it, keepTimeOf = System.currentTimeMillis()) }?.coerceAtMost(System.currentTimeMillis()); showDatePicker = false }) { Text(tr("OK")) }
            },
            dismissButton = { TextButton(onClick = { showDatePicker = false }) { Text(tr("Cancel")) } },
        ) { DatePicker(state = state) }
    }
    if (confirmDelete && existing != null) {
        AlertDialog(
            onDismissRequest = { confirmDelete = false },
            title = { Text(tr("Delete these beans?")) },
            text = { Text(tr("Brews keep their data but lose the link to these beans.")) },
            confirmButton = {
                TextButton(onClick = { container.repository.deleteBean(existing.id); confirmDelete = false; nav.popBackStack() }) {
                    Text(tr("Delete"), color = Color(0xFFFF3B30))
                }
            },
            dismissButton = { TextButton(onClick = { confirmDelete = false }) { Text(tr("Cancel")) } },
        )
    }
}

/**
 * Photo of the bag and label scan: system camera app or photo picker, so BrewCurve needs no camera or storage
 * permission. The label text is read with Tesseract on the phone, nothing is uploaded.
 */
@Composable
private fun BeanPhotoCard(
    photo: ByteArray?,
    roast: RoastLevel,
    onChange: (ByteArray?) -> Unit,
    onScan: (com.brewlog.app.domain.LabelParser.Result) -> Unit,
) {
    val context = androidx.compose.ui.platform.LocalContext.current
    val scope = androidx.compose.runtime.rememberCoroutineScope()
    var cameraUri by rememberSaveable { mutableStateOf<String?>(null) }
    var scanPurpose by rememberSaveable { mutableStateOf(false) }
    var scanning by remember { mutableStateOf(false) }
    var message by remember { mutableStateOf<String?>(null) }

    fun use(uri: android.net.Uri) {
        val scan = scanPurpose
        scope.launch {
            if (!scan) {
                val bytes = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                    com.brewlog.app.tools.BeanPhoto.bitmap(context, uri)?.let(com.brewlog.app.tools.BeanPhoto::jpeg)
                }
                if (bytes != null) onChange(bytes)
                return@launch
            }
            scanning = true
            message = null
            val bitmap = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
                com.brewlog.app.tools.BeanPhoto.bitmap(context, uri, maxPixels = 2400)
            }
            if (bitmap == null) {
                scanning = false
                message = tr("The photo couldn't be opened.")
                return@launch
            }
            val result = com.brewlog.app.tools.LabelScanner.scan(context, bitmap)
            // The bag photo doubles as the bean's photo when there is none yet.
            if (photo == null) onChange(kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.Default) { com.brewlog.app.tools.BeanPhoto.jpeg(bitmap) })
            scanning = false
            if (result.isEmpty) {
                message = tr("No details found. Try a sharper photo, straight on and in good light.")
            } else {
                message = tr("Found {fields}. Check the fields.", "fields" to result.foundFields.joinToString(", "))
                onScan(result)
            }
        }
    }

    val pick = androidx.activity.compose.rememberLauncherForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia(),
    ) { uri -> if (uri != null) use(uri) }
    val take = androidx.activity.compose.rememberLauncherForActivityResult(
        androidx.activity.result.contract.ActivityResultContracts.TakePicture(),
    ) { ok -> cameraUri?.let { if (ok) use(android.net.Uri.parse(it)) } }

    fun camera(scan: Boolean) {
        scanPurpose = scan
        val dir = java.io.File(context.cacheDir, "photos").apply { mkdirs() }
        val file = java.io.File(dir, "bag.jpg")
        val uri = androidx.core.content.FileProvider.getUriForFile(context, context.packageName + ".fileprovider", file)
        cameraUri = uri.toString()
        runCatching { take.launch(uri) }.onFailure { message = tr("No camera app found. Choose a photo instead.") }
    }

    fun library(scan: Boolean) {
        scanPurpose = scan
        pick.launch(androidx.activity.result.PickVisualMediaRequest(
            androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia.ImageOnly))
    }

    BrewCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            com.brewlog.app.ui.components.BeanThumbnail(null, roast, size = 76.dp, photo = photo)
            Spacer(Modifier.width(14.dp))
            Column {
                Text(tr("Photo"), style = MaterialTheme.typography.labelLarge)
                Row {
                    TextButton(onClick = { camera(false) }) { Text(tr("Take|photo")) }
                    TextButton(onClick = { library(false) }) { Text(tr("Choose|photo")) }
                    if (photo != null) TextButton(onClick = { onChange(null) }) { Text(tr("Remove|photo"), color = MaterialTheme.colorScheme.error) }
                }
                Text(tr("Scan label"), style = MaterialTheme.typography.labelLarge)
                if (scanning) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        androidx.compose.material3.CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                        Spacer(Modifier.width(8.dp))
                        Text(tr("Reading label…"), style = MaterialTheme.typography.bodySmall)
                    }
                } else {
                    Row {
                        TextButton(onClick = { camera(true) }) { Text(tr("Photograph")) }
                        TextButton(onClick = { library(true) }) { Text(tr("From photo")) }
                    }
                }
            }
        }
        message?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
        Text(tr("Scan label reads name, origin, process, varietal, roast date and weight from the bag. The text is recognized on this phone, nothing is uploaded."),
            style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}


/** The roaster: a dropdown of the roasters of your beans so far, filtered by what you type. */
@Composable
private fun RoasterField(value: String, known: List<String>, onChange: (String) -> Unit) {
    var expanded by remember { mutableStateOf(false) }
    val suggestions = if (expanded) RoasterSuggestions.matching(known, value, limit = 20) else emptyList()
    Box {
        OutlinedTextField(
            value, { onChange(it); expanded = true }, label = { Text(tr("Roaster")) }, singleLine = true,
            modifier = Modifier.fillMaxWidth(),
            trailingIcon = if (known.isEmpty()) null else ({
                IconButton(onClick = { expanded = !expanded }) {
                    Icon(Icons.Filled.ArrowDropDown, contentDescription = tr("Roasters"))
                }
            }),
        )
        DropdownMenu(
            expanded = suggestions.isNotEmpty(),
            onDismissRequest = { expanded = false },
            properties = androidx.compose.ui.window.PopupProperties(focusable = false),
        ) {
            suggestions.forEach { name ->
                DropdownMenuItem(text = { Text(name) }, onClick = { onChange(name); expanded = false })
            }
        }
    }
}

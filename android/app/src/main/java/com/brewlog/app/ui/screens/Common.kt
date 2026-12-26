@file:OptIn(ExperimentalMaterial3Api::class)

package com.brewlog.app.ui.screens

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.calculateEndPadding
import androidx.compose.foundation.layout.calculateStartPadding
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.VerticalAlignBottom
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedIconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.brewlog.app.domain.Lang
import com.brewlog.app.domain.clamped
import com.brewlog.app.domain.tr
import com.brewlog.app.ui.components.springy

/** Screen with a top app bar (optional back button) on the grouped background. */
@Composable
fun BrewScreen(
    title: String = "",
    onBack: (() -> Unit)? = null,
    actions: @Composable RowScope.() -> Unit = {},
    bottomBar: @Composable () -> Unit = {},
    titleContent: (@Composable () -> Unit)? = null,
    /** A tab's title: wears the season's hat. */
    seasonal: Boolean = false,
    /** On a wide screen the page keeps this width, in the middle. Unlimited for pages with columns of their own. */
    maxWidth: Dp = 640.dp,
    content: @Composable (PaddingValues) -> Unit,
) = BoxWithConstraints {
    val side = ((this.maxWidth - maxWidth) / 2).coerceAtLeast(0.dp)
    Scaffold(
        containerColor = MaterialTheme.colorScheme.background,
        topBar = {
            TopAppBar(
                modifier = Modifier.padding(horizontal = side),
                title = {
                    if (titleContent != null) {
                        titleContent()
                    } else if (seasonal) {
                        com.brewlog.app.ui.components.SeasonTitle(title)
                    } else {
                        Text(title, fontWeight = FontWeight.SemiBold)
                    }
                },
                navigationIcon = {
                    if (onBack != null) {
                        IconButton(onClick = onBack) { Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = tr("Back")) }
                    }
                },
                actions = actions,
                colors = TopAppBarDefaults.topAppBarColors(containerColor = MaterialTheme.colorScheme.background),
            )
        },
        bottomBar = { Box(Modifier.padding(horizontal = side)) { bottomBar() } },
    ) { padding ->
        content(PaddingValues(side, padding.calculateTopPadding(), side, padding.calculateBottomPadding()))
    }
}

/** Vertically scrolling list of cards with standard spacing. */
@Composable
fun CardList(padding: PaddingValues, content: LazyListScope.() -> Unit) {
    val direction = LocalLayoutDirection.current
    LazyColumn(
        Modifier.fillMaxSize(),
        contentPadding = PaddingValues(
            start = padding.calculateStartPadding(direction) + 16.dp, end = padding.calculateEndPadding(direction) + 16.dp,
            top = padding.calculateTopPadding() + 4.dp,
            bottom = padding.calculateBottomPadding() + 24.dp,
        ),
        verticalArrangement = Arrangement.spacedBy(14.dp),
        content = content,
    )
}

/** Two lists of cards next to each other for an unfolded phone. Each scrolls by itself, the fold runs between them. */
@Composable
fun CardColumns(padding: PaddingValues, left: LazyListScope.() -> Unit, right: LazyListScope.() -> Unit) {
    Row(Modifier.fillMaxSize()) {
        Box(Modifier.weight(1f)) { CardList(padding, left) }
        Box(Modifier.weight(1f)) { CardList(padding, right) }
    }
}

@Composable
fun PrimaryButton(text: String, icon: ImageVector? = null, modifier: Modifier = Modifier,
                  color: Color = MaterialTheme.colorScheme.primary, enabled: Boolean = true, onClick: () -> Unit) {
    val source = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    Button(
        onClick = onClick,
        enabled = enabled,
        interactionSource = source,
        modifier = modifier.springy(source).fillMaxWidth().height(56.dp),
        shape = RoundedCornerShape(18.dp),
        colors = ButtonDefaults.buttonColors(containerColor = color, contentColor = Color.White),
    ) {
        if (icon != null) {
            Icon(icon, null)
            Spacer(Modifier.width(8.dp))
        }
        Text(text, fontWeight = FontWeight.SemiBold)
    }
}

/**
 * A big secondary action next to the main button of a screen (Tare, Back, Skip …): icon over title. In a row give each
 * one `Modifier.weight(1f)`. `tinted` marks the one used most.
 */
@Composable
fun ActionTile(title: String, icon: ImageVector, modifier: Modifier = Modifier, tinted: Boolean = false, onClick: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    val source = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    androidx.compose.material3.Surface(
        onClick = onClick,
        interactionSource = source,
        modifier = modifier.springy(source).height(68.dp),
        shape = RoundedCornerShape(18.dp),
        color = if (tinted) colors.primary.copy(alpha = 0.18f) else colors.surface,
        contentColor = if (tinted) colors.primary else colors.onSurface,
    ) {
        Column(
            Modifier.padding(horizontal = 6.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.Center,
        ) {
            Icon(icon, null, Modifier.size(24.dp))
            Spacer(Modifier.height(4.dp))
            Text(title, style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.SemiBold, maxLines = 1,
                overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis)
        }
    }
}

/** Tare wherever the scale's weight is shown outside of a brew: 48 dp high, easy to hit with wet hands. */
@Composable
fun TareChip(onClick: () -> Unit) {
    val source = remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    androidx.compose.material3.FilledTonalButton(
        onClick = onClick,
        interactionSource = source,
        modifier = Modifier.springy(source).height(48.dp),
        contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 18.dp),
    ) {
        Icon(Icons.Filled.VerticalAlignBottom, null, Modifier.size(18.dp))
        Spacer(Modifier.width(6.dp))
        Text(tr("Tare"), fontWeight = FontWeight.SemiBold)
    }
}

/** "Label    [−] value [+]" row. */
@Composable
fun StepperRow(label: String, value: String, icon: ImageVector? = null, onMinus: () -> Unit, onPlus: () -> Unit) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        if (icon != null) {
            Icon(icon, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            Spacer(Modifier.width(8.dp))
        }
        Text(label, Modifier.weight(1f))
        OutlinedIconButton(onClick = onMinus) { Icon(Icons.Filled.Remove, contentDescription = tr("Less")) }
        Text(value, Modifier.width(72.dp), fontWeight = FontWeight.SemiBold, textAlign = androidx.compose.ui.text.style.TextAlign.Center)
        OutlinedIconButton(onClick = onPlus) { Icon(Icons.Filled.Add, contentDescription = tr("More")) }
    }
}

/** Decimal text field that accepts "," and "." and reports parsed, clamped values. Without a [label] it needs a title next to it. */
@Composable
fun NumberField(
    label: String?,
    value: Double?,
    onValue: (Double?) -> Unit,
    modifier: Modifier = Modifier,
    range: ClosedFloatingPointRange<Double> = 0.0..100_000.0,
    decimals: Int = 1,
    unit: String? = null,
) {
    var text by rememberSaveable { mutableStateOf(value?.let { formatNumber(it, decimals) } ?: "") }
    LaunchedEffect(value) { text = numberText(text, value, decimals, range.start) }
    OutlinedTextField(
        value = text,
        onValueChange = { input ->
            text = input.filter { it.isDigit() || it == '.' || it == ',' }.take(10)
            onValue(parseNumber(text)?.clamped(range.start, range.endInclusive))
        },
        label = label?.let { { Text(it) } },
        suffix = unit?.let { { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) } },
        singleLine = true,
        keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Decimal),
        // Done typing: a number below the range becomes the smallest one allowed.
        modifier = modifier.onFocusChanged { if (!it.isFocused) text = numberText(text, value, decimals) },
    )
}

/**
 * What a number field shows for [value]: what is being typed ("18.") stays as it is while it means the same number. While
 * typing also a start below the range's [min], where [value] is [min] already: the "0" of "0.25", the "2" of "250".
 */
fun numberText(typed: String, value: Double?, decimals: Int, min: Double? = null): String {
    val parsed = parseNumber(typed)
    val keep = parsed == value || (parsed != null && min != null && parsed < min && value == min)
    return if (keep) typed else value?.let { formatNumber(it, decimals) } ?: ""
}

/** A word that starts with a capital as a label, inside a line: "clicks". Other languages keep their own capitals. */
fun String.inSentence(): String = if (Lang.language == "en") lowercase() else this

fun parseNumber(text: String): Double? = text.replace(',', '.').toDoubleOrNull()?.takeIf { it.isFinite() }

fun formatNumber(value: Double, decimals: Int): String {
    val rounded = String.format(java.util.Locale.US, "%.${decimals}f", value)
    return if (rounded.contains('.')) rounded.trimEnd('0').trimEnd('.') else rounded
}

@Composable
fun ColumnScope.CardSpacer() = Spacer(Modifier.height(12.dp))

@Composable
fun EmptyState(title: String, message: String, icon: ImageVector, action: (@Composable () -> Unit)? = null) {
    Box(Modifier.fillMaxSize().padding(32.dp), contentAlignment = Alignment.Center) {
        androidx.compose.foundation.layout.Column(horizontalAlignment = Alignment.CenterHorizontally) {
            Icon(icon, null, Modifier.padding(bottom = 12.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
            Text(title, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
            Spacer(Modifier.height(6.dp))
            Text(message, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = androidx.compose.ui.text.style.TextAlign.Center)
            if (action != null) {
                Spacer(Modifier.height(16.dp))
                action()
            }
        }
    }
}

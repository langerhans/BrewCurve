package com.brewlog.app.ui.screens

import androidx.compose.material.icons.filled.Delete
import androidx.compose.foundation.clickable
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Send
import androidx.compose.material.icons.filled.AccountCircle
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Bluetooth
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Coffee
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Thermostat
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Card
import androidx.compose.material3.CardDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardCapitalization
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.brewlog.app.AppContainer
import com.brewlog.app.LocalContainer
import com.brewlog.app.data.DataImporter
import com.brewlog.app.domain.Recipe
import com.brewlog.app.domain.num1
import com.brewlog.app.domain.tr
import com.brewlog.app.machine.LaMarzoccoCloud
import com.brewlog.app.machine.MachineManager
import kotlinx.coroutines.launch
import com.brewlog.app.machine.MachineConnection
import com.brewlog.app.machine.MachineKind
import com.brewlog.app.machine.MachineMode
import com.brewlog.app.machine.MachineProfileSummary
import com.brewlog.app.machine.gaggiMateUrl
import com.brewlog.app.scale.ScaleConnectionState
import com.brewlog.app.ui.components.BrewCard
import com.brewlog.app.ui.components.PillChip
import com.brewlog.app.ui.components.SectionHeader
import com.brewlog.app.ui.components.StatView

// Port of MachineCard.swift and the machine part of SettingsView (iOS) / screens/Machine.tsx (web).

private fun connectionText(connection: MachineConnection, brewing: Boolean): String =
    if (connection == MachineConnection.CONNECTED && brewing) tr("Brewing") else connection.label

/**
 * The espresso machine at the top of the Brew tab (espresso), like MachineCard.swift: its state, the boiler heating
 * up to the target, pressure, mode and the temperature nudge. Everything set for the shot is in the shot card below.
 */
@Composable
fun MachineCard(recipe: Recipe, dose: Double, temperature: Double, onOpenSettings: () -> Unit) {
    val machine = LocalContainer.current.machine
    val state by machine.state.collectAsStateWithLifecycle()
    val status = state.status
    val temp = status.temperature
    val target = status.targetTemperature
    val heat = if (temp != null && target != null && target > 30) ((temp - 20) / (target - 20)).coerceIn(0.0, 1.0) else null
    val atTemperature = temp != null && target != null && kotlin.math.abs(temp - target) <= 1.5
    val (stateText, stateColor) = when (state.connection) {
        MachineConnection.OFF -> tr("Off") to MaterialTheme.colorScheme.onSurfaceVariant
        MachineConnection.CONNECTING -> tr("Connecting…") to com.brewlog.app.ui.theme.WarnOrange
        MachineConnection.UNREACHABLE -> tr("Offline") to Color(0xFFFF3B30)
        MachineConnection.CONNECTED -> when {
            status.isBrewing -> tr("Brewing") to com.brewlog.app.ui.theme.GoodGreen
            heat != null && atTemperature -> tr("Ready") to com.brewlog.app.ui.theme.GoodGreen
            heat != null -> tr("Heating") to com.brewlog.app.ui.theme.WarnOrange
            else -> tr("Connected") to com.brewlog.app.ui.theme.GoodGreen
        }
    }
    BrewCard {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Icon(Icons.Filled.Coffee, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(24.dp))
            Spacer(Modifier.width(10.dp))
            Column(Modifier.weight(1f)) {
                Text(if (state.kind == MachineKind.NONE) tr("Espresso machine") else machine.displayName,
                    style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, maxLines = 1)
                if (state.kind != MachineKind.NONE) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.size(7.dp).background(stateColor, androidx.compose.foundation.shape.CircleShape))
                        Spacer(Modifier.width(5.dp))
                        Text(stateText, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
            IconButton(onClick = onOpenSettings) {
                Icon(Icons.Filled.Settings, contentDescription = tr("Machine settings"), tint = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        when {
            state.kind == MachineKind.NONE -> {
                Spacer(Modifier.height(8.dp))
                Text(tr("Connect a GaggiMate to record pressure and temperature, start shots from here and send recipes as profiles. Without one, BrewCurve times the shot with your scale."),
                    style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                TextButton(onClick = onOpenSettings) { Text(tr("Set up machine")) }
            }
            state.connection != MachineConnection.CONNECTED -> {
                Spacer(Modifier.height(8.dp))
                Text(if (state.connection == MachineConnection.CONNECTING) tr("Connecting to {host}…", "host" to state.host)
                    else tr("Can't reach {host}. Is the machine on and in the same Wi-Fi?", "host" to state.host),
                    style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            else -> {
                Spacer(Modifier.height(12.dp))
                val big = MaterialTheme.typography.headlineLarge.copy(fontWeight = FontWeight.SemiBold, fontFeatureSettings = "tnum")
                Row(verticalAlignment = Alignment.Bottom) {
                    Column(Modifier.weight(1f)) {
                        Row(verticalAlignment = Alignment.Bottom) {
                            Text(temp?.let { "${num1(it)}°" } ?: "–", style = big)
                            target?.let {
                                Spacer(Modifier.width(4.dp))
                                Text("/ ${it.toInt()}°", style = MaterialTheme.typography.titleMedium,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(bottom = 4.dp))
                            }
                        }
                        Text(tr("Boiler"), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                    if (machine.readsPressure) {
                        Column(horizontalAlignment = Alignment.End) {
                            Row(verticalAlignment = Alignment.Bottom) {
                                Text(status.pressure?.let { num1(it) } ?: "–", style = big)
                                Spacer(Modifier.width(3.dp))
                                Text("bar", style = MaterialTheme.typography.titleMedium,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(bottom = 4.dp))
                            }
                            Text(tr("Pressure"), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
                heat?.let {
                    Spacer(Modifier.height(8.dp))
                    androidx.compose.material3.LinearProgressIndicator(
                        progress = { it.toFloat() },
                        modifier = Modifier.fillMaxWidth(),
                        color = if (atTemperature) com.brewlog.app.ui.theme.GoodGreen else com.brewlog.app.ui.theme.WarnOrange,
                    )
                }
                if (com.brewlog.app.machine.MachineCapability.START_STOP in state.kind.capabilities) {
                    Spacer(Modifier.height(12.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                        MachineMode.entries.forEach { mode ->
                            PillChip(mode.title, (status.mode ?: 0) == mode.value) { machine.setMode(mode) }
                        }
                    }
                }
                Spacer(Modifier.height(8.dp))
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    if (machine.canChooseProfile) {
                        FilledTonalButton(onClick = { machine.sendProfile(recipe, dose, temperature) }, modifier = Modifier.weight(1f)) {
                            Icon(Icons.AutoMirrored.Filled.Send, null, modifier = Modifier.size(16.dp))
                            Spacer(Modifier.width(6.dp))
                            Text(tr("Send recipe"), maxLines = 1)
                        }
                    } else {
                        Spacer(Modifier.weight(1f))
                    }
                    if (com.brewlog.app.machine.MachineCapability.TEMPERATURE_NUDGE in state.kind.capabilities) {
                        Surface(shape = RoundedCornerShape(50), color = MaterialTheme.colorScheme.surfaceVariant) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                IconButton(onClick = { machine.nudgeTemperature(false) }) {
                                    Icon(Icons.Filled.Remove, contentDescription = tr("1 °C cooler"), tint = MaterialTheme.colorScheme.primary)
                                }
                                Icon(Icons.Filled.Thermostat, null, tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(18.dp))
                                IconButton(onClick = { machine.nudgeTemperature(true) }) {
                                    Icon(Icons.Filled.Add, contentDescription = tr("1 °C hotter"), tint = MaterialTheme.colorScheme.primary)
                                }
                            }
                        }
                    }
                }
                state.notice?.let { Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant) }
                status.systemMessage?.takeIf { it.isNotEmpty() }?.let {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Filled.Warning, null, tint = Color(0xFFFF9500), modifier = Modifier.size(14.dp))
                        Spacer(Modifier.width(4.dp))
                        Text(it, style = MaterialTheme.typography.bodySmall, color = Color(0xFFFF9500))
                    }
                }
            }
        }
    }
}

/** Settings: which espresso machine and where to find it. */
@Composable
fun EspressoMachineSettingsCard() {
    val container = LocalContainer.current
    val machine = container.machine
    val state by machine.state.collectAsStateWithLifecycle()
    var host by remember { mutableStateOf(state.host) }
    var importLoading by remember { mutableStateOf(false) }
    var importMessage by remember { mutableStateOf<String?>(null) }
    var showDecentSheet by remember { mutableStateOf(false) }
    val valid = gaggiMateUrl(host) != null
    SectionHeader(tr("Espresso machine"))
    Spacer(Modifier.height(8.dp))
    BrewCard {
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            MachineKind.entries.forEach { kind ->
                PillChip(kind.title, state.kind == kind) { machine.configure(kind, if (valid) host else state.host) }
            }
        }
        if (state.kind == MachineKind.GAGGIMATE) {
            Spacer(Modifier.height(8.dp))
            OutlinedTextField(
                value = host, onValueChange = { host = it.take(253) }, label = { Text(tr("Address")) }, singleLine = true,
                isError = !valid, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri),
                modifier = Modifier.fillMaxWidth(),
            )
            if (!valid) Text(tr("Enter a host name like gaggimate.local or an IP address like 192.168.1.20."), style = MaterialTheme.typography.bodySmall, color = Color(0xFFFF9500))
            Row(verticalAlignment = Alignment.CenterVertically) {
                TextButton(onClick = { machine.configure(MachineKind.GAGGIMATE, host) }, enabled = valid && host != state.host) { Text(tr("Connect")) }
            }
            HorizontalDivider(Modifier.padding(vertical = 4.dp))
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable(enabled = state.isConnected && !importLoading) {
                        importLoading = true
                        importMessage = null
                        machine.fetchProfiles { recipes ->
                            importLoading = false
                            if (recipes == null) {
                                importMessage = tr("The machine didn't send its profiles. Check the connection and try again.")
                            } else if (recipes.isEmpty()) {
                                importMessage = tr("No brew profiles on the machine besides the ones BrewCurve sent.")
                            } else {
                                val summary = DataImporter.importRecipes(recipes, container.repository, container.presets)
                                importMessage = tr("{result} They're with the espresso recipes.", "result" to summary.message)
                            }
                        }
                    }
                    .padding(vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Filled.Download, contentDescription = null, modifier = Modifier.size(18.dp), tint = MaterialTheme.colorScheme.primary)
                Spacer(Modifier.width(8.dp))
                Text(tr("Import profiles as recipes"), Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
                if (importLoading) {
                    CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
                }
            }
            importMessage?.let {
                Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        if (state.kind == MachineKind.DECENT) {
            val decent = machine.decent
            val connectedName by decent.connectedName.collectAsStateWithLifecycle()
            Spacer(Modifier.height(8.dp))
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable { showDecentSheet = true }
                    .padding(vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Filled.Bluetooth, contentDescription = null, modifier = Modifier.size(18.dp), tint = MaterialTheme.colorScheme.primary)
                Spacer(Modifier.width(8.dp))
                Text("DE1", Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
                Text(
                    if (decent.hasSavedMachine) (connectedName ?: tr("Paired")) else tr("Find machine"),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        if (state.kind == MachineKind.LA_MARZOCCO) {
            val cloud = machine.laMarzocco
            var showLMSheet by remember { mutableStateOf(false) }
            val signedInAs by cloud.signedInAs.collectAsStateWithLifecycle()
            val currentMachine by cloud.machine.collectAsStateWithLifecycle()
            Spacer(Modifier.height(8.dp))
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .clickable { showLMSheet = true }
                    .padding(vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Default.AccountCircle, contentDescription = null, modifier = Modifier.size(18.dp), tint = MaterialTheme.colorScheme.primary)
                Spacer(Modifier.width(8.dp))
                Text(tr("La Marzocco account"), Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
                Text(
                    currentMachine?.name ?: (if (signedInAs == null) tr("Sign in") else tr("Choose machine")),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            if (showLMSheet) {
                LaMarzoccoAccountSheet(cloud, machine) { showLMSheet = false }
            }
        }
        if (state.kind != MachineKind.NONE) {
            Row(Modifier.fillMaxWidth().padding(vertical = 6.dp)) {
                Text(tr("Status"), Modifier.weight(1f))
                Text(connectionText(state.connection, state.status.isBrewing) +
                    (state.status.temperature?.takeIf { state.connection == MachineConnection.CONNECTED }?.let { " · ${num1(it)} °C" } ?: ""),
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        val explText = when (state.kind) {
            MachineKind.GAGGIMATE -> tr("GaggiMate: BrewCurve connects over your Wi-Fi, records pressure, temperature and flow, follows the shot and can start it, switch modes and send recipes as profiles. Use the address from GaggiMate's web interface (the IP address works if your phone can't resolve gaggimate.local). Your scale can stay connected to GaggiMate; BrewCurve then reads the weight from there.")
            MachineKind.DECENT -> tr("Decent DE1: BrewCurve connects over Bluetooth, records live pressure, flow and head temperature, follows the shot and can start and stop it. Close the Decent tablet app first: the DE1 talks to one app at a time.")
            MachineKind.LA_MARZOCCO -> tr("La Marzocco: BrewCurve connects through your La Marzocco account, turns the machine on and off and sets boiler temperatures.")
            MachineKind.DEMO -> tr("Demo machine: simulated espresso machine with realistic pressure, temperature and flow curves.")
            MachineKind.NONE -> tr("Without a machine, BrewCurve times your espresso shots with your scale.")
        }
        Text(explText, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    if (showDecentSheet) DecentConnectSheet { showDecentSheet = false }
}

/** GaggiMate refused to start because of a warning (e.g. low water): ask whether to start anyway. */
@Composable
fun MachineWarningDialog() {
    val machine = LocalContainer.current.machine
    val state by machine.state.collectAsStateWithLifecycle()
    if (state.startBlockedBy.isEmpty()) return
    AlertDialog(
        onDismissRequest = { machine.dismissStartWarning() },
        title = { Text(tr("The machine reports a warning")) },
        text = { Text(tr("GaggiMate didn't start the shot ({warnings}). Check the machine first.", "warnings" to state.startBlockedBy.joinToString())) },
        confirmButton = { TextButton(onClick = { machine.startShot(ignoreWarnings = true) }) { Text(tr("Start anyway"), color = Color(0xFFFF3B30)) } },
        dismissButton = { TextButton(onClick = { machine.dismissStartWarning() }) { Text(tr("Cancel")) } },
    )
}

private fun resolveProfileRecipe(profile: MachineProfileSummary, container: AppContainer): Recipe? {
    val saved = container.repository.data.value.customRecipes
    fun savedRecipe(id: String): Recipe? = saved.firstOrNull { it.id == id }
    if (profile.isBrewCurves) {
        val id = container.machine.recipeIdForProfile(profile.id)
        if (id != null) {
            container.presets.firstOrNull { it.id == id }?.let { return it }
            savedRecipe(id)?.let { return it }
        }
        return profile.recipe
    }
    val recipe = profile.recipe ?: return null
    if (container.machine.kind == MachineKind.DEMO) return recipe
    savedRecipe(recipe.id)?.let { return it }
    container.repository.upsertRecipe(recipe)
    return recipe
}

/** Modal sheet listing the profiles stored on the machine. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun MachineProfilesSheet(onDismiss: () -> Unit) {
    val container = LocalContainer.current
    val machine = container.machine
    val state by machine.state.collectAsStateWithLifecycle()
    var deleting by remember { mutableStateOf<com.brewlog.app.machine.MachineProfileSummary?>(null) }

    LaunchedEffect(Unit) {
        machine.refreshProfiles()
    }
    deleting?.let { profile ->
        AlertDialog(
            onDismissRequest = { deleting = null },
            title = { Text(tr("Delete {profile} from {machine}?", "profile" to profile.label, "machine" to machine.displayName)) },
            text = { Text(tr("The profile is removed from the machine. Recipes in BrewCurve stay.")) },
            confirmButton = {
                TextButton(onClick = { machine.deleteProfile(profile.id); deleting = null }) {
                    Text(tr("Delete"), color = Color(0xFFD32F2F))
                }
            },
            dismissButton = { TextButton(onClick = { deleting = null }) { Text(tr("Cancel")) } },
        )
    }

    ModalBottomSheet(onDismissRequest = onDismiss) {
        Column(
            Modifier
                .padding(horizontal = 20.dp)
                .padding(bottom = 24.dp)
                .navigationBarsPadding(),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(tr("Machine profiles"), style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
                TextButton(onClick = onDismiss) { Text(tr("Done")) }
            }

            if (!state.isConnected) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Filled.Warning, null, tint = Color(0xFFFF9500), modifier = Modifier.size(18.dp))
                    Spacer(Modifier.width(8.dp))
                    Text(tr("The machine isn't connected."), color = Color(0xFFFF9500), style = MaterialTheme.typography.bodyMedium)
                }
            } else if (state.profiles.isEmpty()) {
                if (state.profilesLoading) {
                    Box(Modifier.fillMaxWidth().padding(vertical = 16.dp), contentAlignment = Alignment.Center) {
                        CircularProgressIndicator(modifier = Modifier.size(24.dp))
                    }
                } else {
                    Text(tr("No profiles on the machine."), color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
                }
            }

            LazyColumn(
                modifier = Modifier.weight(1f, fill = false),
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                items(state.profiles, key = { it.id }) { profile ->
                    Surface(
                        onClick = {
                            // Brew with it here right away; the machine doesn't always answer the select.
                            resolveProfileRecipe(profile, container)?.let { container.espressoSetup.select(it) }
                            machine.selectProfile(profile.id)
                            onDismiss()
                        },
                        enabled = state.isConnected,
                        shape = RoundedCornerShape(12.dp),
                        color = Color.Transparent,
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        Row(
                            Modifier.fillMaxWidth().padding(vertical = 10.dp, horizontal = 4.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Text(
                                profile.label,
                                style = MaterialTheme.typography.bodyLarge,
                                fontWeight = if (profile.isSelected) FontWeight.SemiBold else FontWeight.Normal,
                                color = MaterialTheme.colorScheme.onSurface,
                            )
                            if (profile.isFavorite) {
                                Spacer(Modifier.width(6.dp))
                                Icon(Icons.Filled.Star, contentDescription = tr("Favorite"), tint = Color(0xFFFFCC00), modifier = Modifier.size(16.dp))
                            }
                            Spacer(Modifier.weight(1f))
                            if (profile.isSelected) {
                                Icon(Icons.Filled.Check, contentDescription = tr("Selected"), tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(20.dp))
                            }
                            IconButton(onClick = { deleting = profile }) {
                                Icon(Icons.Filled.Delete, contentDescription = tr("Delete from the machine"),
                                    tint = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.size(20.dp))
                            }
                        }
                    }
                }
            }

            state.notice?.let { notice ->
                Text(notice, color = Color(0xFFFF9500), style = MaterialTheme.typography.bodySmall)
            }
            Text(
                tr("Tap a profile to brew with it: it is selected on the machine and here, with its yield, time and pressure. The bin deletes it from the machine."),
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                style = MaterialTheme.typography.bodySmall,
            )
        }
    }
}

/** Find a Decent DE1 nearby and pair it, or forget the paired one. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun DecentConnectSheet(onDismiss: () -> Unit) {
    val container = LocalContainer.current
    val machine = container.machine
    val decent = machine.decent
    val state by decent.state.collectAsStateWithLifecycle()
    val discovered by decent.discovered.collectAsStateWithLifecycle()
    val connectedName by decent.connectedName.collectAsStateWithLifecycle()
    val askBluetooth = rememberBluetoothAccess { decent.startScan() }

    LaunchedEffect(Unit) {
        if (state != ScaleConnectionState.CONNECTED) askBluetooth()
    }
    DisposableEffect(Unit) {
        onDispose { decent.stopScan() }
    }

    ModalBottomSheet(onDismissRequest = onDismiss) {
        Column(
            Modifier
                .padding(horizontal = 20.dp)
                .padding(bottom = 24.dp)
                .navigationBarsPadding(),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text("Decent DE1", style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
                TextButton(onClick = onDismiss) { Text(tr("Done")) }
            }

            Surface(shape = RoundedCornerShape(12.dp), color = MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.5f)) {
                Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(Icons.Filled.Coffee, null, tint = MaterialTheme.colorScheme.primary, modifier = Modifier.size(20.dp))
                        Spacer(Modifier.width(8.dp))
                        Text(
                            connectedName ?: state.label,
                            style = MaterialTheme.typography.titleMedium,
                            fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.weight(1f),
                        )
                        if (state == ScaleConnectionState.SCANNING || state == ScaleConnectionState.CONNECTING) {
                            CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
                        }
                    }
                    if (decent.hasSavedMachine) {
                        TextButton(
                            onClick = { machine.forgetDecent() },
                        ) {
                            Text(tr("Disconnect & forget"), color = Color(0xFFFF3B30))
                        }
                    }
                }
            }

            Text(
                tr("Switch the DE1 on and keep the phone nearby. Close the Decent tablet app first: the DE1 talks to one app at a time."),
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                style = MaterialTheme.typography.bodySmall,
            )

            if (state != ScaleConnectionState.CONNECTED) {
                Text(tr("Nearby machines"), style = MaterialTheme.typography.titleSmall, fontWeight = FontWeight.SemiBold)
                if (discovered.isEmpty()) {
                    Text(
                        if (state == ScaleConnectionState.SCANNING) tr("Searching…") else tr("Tap Search to find your DE1"),
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        style = MaterialTheme.typography.bodyMedium,
                    )
                }
                LazyColumn(
                    modifier = Modifier.weight(1f, fill = false),
                    verticalArrangement = Arrangement.spacedBy(4.dp),
                ) {
                    items(discovered, key = { it.address }) { device ->
                        Surface(
                            onClick = { machine.connectDecent(device.address) },
                            shape = RoundedCornerShape(8.dp),
                            color = Color.Transparent,
                            modifier = Modifier.fillMaxWidth(),
                        ) {
                            Row(
                                Modifier.fillMaxWidth().padding(vertical = 8.dp, horizontal = 4.dp),
                                verticalAlignment = Alignment.CenterVertically,
                            ) {
                                Icon(Icons.Filled.Coffee, null, modifier = Modifier.size(18.dp), tint = MaterialTheme.colorScheme.primary)
                                Spacer(Modifier.width(8.dp))
                                Text(device.name, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
                                Text("${device.rssi} dBm", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                            }
                        }
                    }
                }
                FilledTonalButton(
                    onClick = {
                        if (state == ScaleConnectionState.SCANNING) decent.stopScan() else askBluetooth()
                    },
                    modifier = Modifier.fillMaxWidth(),
                ) {
                    Text(if (state == ScaleConnectionState.SCANNING) tr("Stop searching") else tr("Search"))
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun LaMarzoccoAccountSheet(
    cloud: LaMarzoccoCloud,
    machine: MachineManager,
    onDismiss: () -> Unit,
) {
    val signedInAs by cloud.signedInAs.collectAsStateWithLifecycle()
    val currentMachine by cloud.machine.collectAsStateWithLifecycle()
    val machines by cloud.machines.collectAsStateWithLifecycle()

    var username by remember { mutableStateOf("") }
    var password by remember { mutableStateOf("") }
    var working by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()

    ModalBottomSheet(onDismissRequest = onDismiss) {
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .padding(horizontal = 24.dp)
                .padding(bottom = 32.dp),
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text("La Marzocco", style = MaterialTheme.typography.titleLarge)
                TextButton(onClick = onDismiss) { Text(tr("Done")) }
            }

            Spacer(Modifier.height(16.dp))

            val account = signedInAs
            if (account != null) {
                Card(
                    modifier = Modifier.fillMaxWidth(),
                    colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surfaceVariant),
                ) {
                    Column(Modifier.padding(16.dp)) {
                        Text(tr("Signed in as"), style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Text(account, style = MaterialTheme.typography.bodyLarge)
                        Spacer(Modifier.height(12.dp))
                        TextButton(
                            onClick = {
                                cloud.signOut()
                                machine.laMarzoccoChanged()
                            },
                            colors = ButtonDefaults.textButtonColors(contentColor = MaterialTheme.colorScheme.error),
                        ) {
                            Text(tr("Sign out"))
                        }
                    }
                }
                Spacer(Modifier.height(8.dp))
                Text(
                    tr("Signing out deletes your login and BrewCurve's key from this phone. Nothing is sent to La Marzocco afterwards."),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )

                Spacer(Modifier.height(20.dp))
                Text(tr("Machine"), style = MaterialTheme.typography.titleMedium)
                Spacer(Modifier.height(8.dp))

                if (machines.isEmpty() && currentMachine != null) {
                    Card(
                        modifier = Modifier.fillMaxWidth().padding(vertical = 4.dp),
                        colors = CardDefaults.cardColors(containerColor = MaterialTheme.colorScheme.surface),
                    ) {
                        Row(
                            Modifier.fillMaxWidth().padding(16.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Column {
                                Text(currentMachine!!.name, style = MaterialTheme.typography.bodyLarge)
                                if (currentMachine!!.model.isNotEmpty()) {
                                    Text(currentMachine!!.model, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                            }
                            Icon(Icons.Default.Check, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
                        }
                    }
                }

                machines.forEach { item ->
                    val isSelected = item.id == currentMachine?.id
                    Card(
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 4.dp)
                            .clickable {
                                cloud.choose(item)
                                machine.laMarzoccoChanged()
                                onDismiss()
                            },
                        colors = CardDefaults.cardColors(
                            containerColor = if (isSelected) MaterialTheme.colorScheme.primaryContainer else MaterialTheme.colorScheme.surface,
                        ),
                    ) {
                        Row(
                            Modifier.fillMaxWidth().padding(16.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Column {
                                Text(item.name, style = MaterialTheme.typography.bodyLarge)
                                if (item.model.isNotEmpty()) {
                                    Text(item.model, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                            }
                            if (isSelected) {
                                Icon(Icons.Default.Check, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
                            }
                        }
                    }
                }

                Spacer(Modifier.height(8.dp))
                OutlinedButton(
                    onClick = {
                        working = true
                        error = null
                        scope.launch {
                            try {
                                val list = cloud.reloadMachines()
                                if (list.isEmpty()) error = tr("No coffee machine in this La Marzocco account.")
                            } catch (e: Exception) {
                                error = e.message ?: tr("Failed to load machines")
                            } finally {
                                working = false
                            }
                        }
                    },
                    modifier = Modifier.fillMaxWidth(),
                    enabled = !working,
                ) {
                    if (working) {
                        CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp)
                        Spacer(Modifier.width(8.dp))
                    } else {
                        Icon(Icons.Default.Refresh, contentDescription = null, modifier = Modifier.size(18.dp))
                        Spacer(Modifier.width(8.dp))
                    }
                    Text(if (machines.isEmpty()) tr("Show my machines") else tr("Reload machines"))
                }
            } else {
                Text(tr("Your La Marzocco account"), style = MaterialTheme.typography.titleMedium)
                Spacer(Modifier.height(12.dp))

                OutlinedTextField(
                    value = username,
                    onValueChange = { username = it },
                    label = { Text(tr("Email")) },
                    singleLine = true,
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email, capitalization = KeyboardCapitalization.None),
                    modifier = Modifier.fillMaxWidth(),
                )
                Spacer(Modifier.height(12.dp))
                OutlinedTextField(
                    value = password,
                    onValueChange = { password = it },
                    label = { Text(tr("Password")) },
                    singleLine = true,
                    visualTransformation = PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                    modifier = Modifier.fillMaxWidth(),
                )
                Spacer(Modifier.height(12.dp))
                Text(
                    tr("BrewCurve talks to La Marzocco's servers with your La Marzocco account, like their app does. Your login stays in this phone's Keychain. BrewCurve reads whether the machine is on and brewing and its brew temperature, and can switch it on or to standby and change the temperature."),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                Spacer(Modifier.height(16.dp))

                Button(
                    onClick = {
                        working = true
                        error = null
                        scope.launch {
                            try {
                                val list = cloud.signIn(username, password)
                                password = ""
                                if (list.size == 1) {
                                    cloud.choose(list.first())
                                    machine.laMarzoccoChanged()
                                    onDismiss()
                                } else if (list.isEmpty()) {
                                    error = tr("No coffee machine in this La Marzocco account.")
                                }
                            } catch (e: Exception) {
                                error = e.message ?: tr("Sign in failed")
                            } finally {
                                working = false
                            }
                        }
                    },
                    modifier = Modifier.fillMaxWidth(),
                    enabled = !working && username.trim().isNotEmpty() && password.isNotEmpty(),
                ) {
                    if (working) {
                        CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp, color = MaterialTheme.colorScheme.onPrimary)
                        Spacer(Modifier.width(8.dp))
                    }
                    Text(tr("Sign in"))
                }
            }

            if (error != null) {
                Spacer(Modifier.height(12.dp))
                Text(error ?: "", color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
}

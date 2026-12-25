package com.brewlog.app.ui.screens

import androidx.compose.runtime.Composable
import androidx.compose.runtime.saveable.Saver
import androidx.compose.runtime.saveable.rememberSaveable
import kotlinx.serialization.KSerializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.serializer

@PublishedApi
internal val editorJson = Json { encodeDefaults = true; ignoreUnknownKeys = true }

/**
 * The record as it was when the editor opened, null for a new one. Kept with what was typed: an editor can come back much
 * later, when the stored record has moved on. [mergeEdits] needs to know what the editor started from.
 */
@Composable
internal inline fun <reified T : Any> rememberOpened(id: String, crossinline read: () -> T?): T? =
    rememberSaveable(id, saver = openedSaver(serializer<T>())) { Opened(read()) }.record

@PublishedApi
internal class Opened<T : Any>(val record: T?)

@PublishedApi
internal fun <T : Any> openedSaver(serializer: KSerializer<T>): Saver<Opened<T>, String> = Saver(
    save = { opened -> opened.record?.let { editorJson.encodeToString(serializer, it) } ?: "" },
    restore = { saved -> Opened(if (saved.isEmpty()) null else editorJson.decodeFromString(serializer, saved)) },
)

/** [edited] on top of [current]: only what differs from [opened] was changed in the editor, the rest stays as it is now. */
internal inline fun <reified T : Any> mergeEdits(opened: T?, edited: T, current: T?): T = mergeEdits(serializer<T>(), opened, edited, current)

@PublishedApi
internal fun <T : Any> mergeEdits(serializer: KSerializer<T>, opened: T?, edited: T, current: T?): T {
    if (opened == null || current == null || opened == current) return edited
    fun json(value: T) = editorJson.encodeToJsonElement(serializer, value)
    return editorJson.decodeFromJsonElement(serializer, mergeJson(json(opened), json(edited), json(current))!!)
}

@PublishedApi
internal fun mergeJson(opened: JsonElement?, edited: JsonElement?, current: JsonElement?): JsonElement? = when {
    edited == opened -> current
    opened is JsonObject && edited is JsonObject && current is JsonObject ->
        JsonObject((current.keys + edited.keys).mapNotNull { key ->
            mergeJson(opened[key], edited[key], current[key])?.let { key to it }
        }.toMap())
    else -> edited
}

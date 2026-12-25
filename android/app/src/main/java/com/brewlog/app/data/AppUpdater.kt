package com.brewlog.app.data

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import com.brewlog.app.BuildConfig
import com.brewlog.app.domain.tr
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL

data class UpdateInfo(
    val tagName: String,
    val versionName: String,
    val title: String,
    val notes: String,
    val apkUrl: String,
    val apkFileName: String,
    val apkSize: Long,
)

/**
 * Checks for app updates via GitHub Releases API and handles in-app APK installation.
 */
object AppUpdater {
    private val json = Json { ignoreUnknownKeys = true; isLenient = true }
    private val GITHUB_REPO: String = BuildConfig.RELEASE_REPO

    private val _updateState = MutableStateFlow<UpdateState>(UpdateState.Idle)
    val updateState: StateFlow<UpdateState> = _updateState.asStateFlow()

    sealed class UpdateState {
        object Idle : UpdateState()
        object Checking : UpdateState()
        data class Available(val info: UpdateInfo) : UpdateState()
        object UpToDate : UpdateState()
        data class Downloading(val progress: Float) : UpdateState()
        data class ReadyToInstall(val apkFile: File) : UpdateState()
        data class Error(val message: String) : UpdateState()
    }

    suspend fun checkForUpdates(currentVersion: String = BuildConfig.VERSION_NAME): UpdateInfo? = withContext(Dispatchers.IO) {
        _updateState.value = UpdateState.Checking
        try {
            // Not "/releases/latest": a release can be iPhone only, the newest APK is then in an older one.
            val url = URL("https://api.github.com/repos/$GITHUB_REPO/releases?per_page=30")
            val conn = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 10_000
                readTimeout = 15_000
                setRequestProperty("Accept", "application/vnd.github.v3+json")
                setRequestProperty("User-Agent", "BrewCurve-Android")
            }

            val body = conn.inputStream.use { it.readBytes().decodeToString() }
            conn.disconnect()

            val info = newestUpdate(body, currentVersion)
            if (info == null) {
                _updateState.value = UpdateState.UpToDate
                return@withContext null
            }
            _updateState.value = UpdateState.Available(info)
            info
        } catch (e: Exception) {
            _updateState.value = UpdateState.Error(e.localizedMessage ?: tr("Failed to check for updates"))
            null
        }
    }

    /** The newest release with an APK in GitHub's list of releases, null if it isn't newer than [currentVersion]. */
    fun newestUpdate(releases: String, currentVersion: String): UpdateInfo? {
        var newest: UpdateInfo? = null
        for (release in json.parseToJsonElement(releases).jsonArray.map { it.jsonObject }) {
            if (release["draft"]?.jsonPrimitive?.booleanOrNull == true || release["prerelease"]?.jsonPrimitive?.booleanOrNull == true) continue
            val tag = release["tag_name"]?.jsonPrimitive?.contentOrNull ?: continue
            val version = tag.removePrefix("v").removePrefix("V")
            if (!isNewer(newest?.versionName ?: currentVersion.removePrefix("v").removePrefix("V"), version)) continue
            val apk = release["assets"]?.jsonArray?.map { it.jsonObject }
                ?.firstOrNull { it["name"]?.jsonPrimitive?.contentOrNull?.endsWith(".apk", ignoreCase = true) == true } ?: continue
            newest = UpdateInfo(
                tagName = tag,
                versionName = version,
                title = release["name"]?.jsonPrimitive?.contentOrNull ?: tag,
                notes = release["body"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                apkUrl = apk["browser_download_url"]?.jsonPrimitive?.contentOrNull ?: continue,
                apkFileName = apk.getValue("name").jsonPrimitive.content,
                apkSize = apk["size"]?.jsonPrimitive?.longOrNull ?: 0L,
            )
        }
        return newest
    }

    suspend fun downloadAndInstall(context: Context, info: UpdateInfo) = withContext(Dispatchers.IO) {
        _updateState.value = UpdateState.Downloading(0f)
        try {
            deleteDownloads(context)
            val updateDir = File(context.filesDir, "updates").apply { mkdirs() }
            val targetFile = File(updateDir, info.apkFileName)

            val url = URL(info.apkUrl)
            val conn = (url.openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = true
                connectTimeout = 15_000
                readTimeout = 30_000
                setRequestProperty("User-Agent", "BrewCurve-Android")
            }

            val totalBytes = conn.contentLengthLong.takeIf { it > 0 } ?: info.apkSize
            var downloaded = 0L

            conn.inputStream.use { input ->
                FileOutputStream(targetFile).use { output ->
                    val buffer = ByteArray(8 * 1024)
                    var read: Int
                    while (input.read(buffer).also { read = it } != -1) {
                        output.write(buffer, 0, read)
                        downloaded += read
                        if (totalBytes > 0) {
                            _updateState.value = UpdateState.Downloading(downloaded.toFloat() / totalBytes)
                        }
                    }
                }
            }
            conn.disconnect()

            _updateState.value = UpdateState.ReadyToInstall(targetFile)
            withContext(Dispatchers.Main) {
                installApk(context, targetFile)
            }
        } catch (e: Exception) {
            _updateState.value = UpdateState.Error(e.localizedMessage ?: tr("Download failed"))
        }
    }

    /** The APKs of earlier updates, about 40 MB each. */
    fun deleteDownloads(context: Context, olderThan: Long = Long.MAX_VALUE) {
        File(context.filesDir, "updates").listFiles()?.forEach { if (it.lastModified() < olderThan) it.delete() }
    }

    fun installApk(context: Context, apkFile: File) {
        if (!apkFile.exists()) return

        // On Android 8.0+, check if unknown app sources are allowed
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            if (!context.packageManager.canRequestPackageInstalls()) {
                val settingsIntent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES).apply {
                    data = Uri.parse("package:${context.packageName}")
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(settingsIntent)
                return
            }
        }

        val apkUri = FileProvider.getUriForFile(
            context,
            "${context.packageName}.fileprovider",
            apkFile,
        )

        val installIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(apkUri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP)
            putExtra(Intent.EXTRA_NOT_UNKNOWN_SOURCE, true)
        }

        // Explicitly grant read URI permission to the system package installers and Google Play Services
        // so Play Protect's background scanner does not lose access or cause the installer to abort.
        val installerPackages = listOf(
            "com.google.android.packageinstaller",
            "com.android.packageinstaller",
            "com.google.android.gms",
        )
        for (pkg in installerPackages) {
            try {
                context.grantUriPermission(pkg, apkUri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (_: Exception) {}
        }
        val resolveList = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.packageManager.queryIntentActivities(
                installIntent,
                android.content.pm.PackageManager.ResolveInfoFlags.of(android.content.pm.PackageManager.MATCH_DEFAULT_ONLY.toLong()),
            )
        } else {
            @Suppress("DEPRECATION")
            context.packageManager.queryIntentActivities(installIntent, android.content.pm.PackageManager.MATCH_DEFAULT_ONLY)
        }
        for (res in resolveList) {
            try {
                context.grantUriPermission(res.activityInfo.packageName, apkUri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            } catch (_: Exception) {}
        }

        context.startActivity(installIntent)
    }

    /**
     * Compares two semantic version strings (e.g. "1.0.5" vs "1.0.4").
     * Returns true if target is strictly newer than current.
     */
    fun isNewer(current: String, target: String): Boolean {
        val currParts = current.split('.', '-').mapNotNull { it.toIntOrNull() }
        val targetParts = target.split('.', '-').mapNotNull { it.toIntOrNull() }

        val maxLen = maxOf(currParts.size, targetParts.size)
        for (i in 0 until maxLen) {
            val c = currParts.getOrElse(i) { 0 }
            val t = targetParts.getOrElse(i) { 0 }
            if (t > c) return true
            if (t < c) return false
        }
        return false
    }
}

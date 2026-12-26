package com.brewlog.app

import com.brewlog.app.data.AppUpdater
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AppUpdaterTest {
    private fun release(tag: String, vararg files: String, extra: String = "") =
        """{"tag_name": "$tag", "name": "BrewCurve $tag", "body": null $extra, "assets": [${
            files.joinToString { """{"name": "$it", "size": 42, "browser_download_url": "https://example.com/$tag/$it"}""" }}]}"""

    @Test fun findsTheApkBehindAnIphoneOnlyRelease() {
        val releases = "[" + listOf(
            release("v3.6.0", "BrewCurve-3.6.0.ipa"),
            release("v3.5.0", "BrewCurve-3.5.0.ipa", "BrewCurve-3.5.0.apk"),
            release("v3.4.1", "BrewCurve-3.4.1.apk"),
        ).joinToString() + "]"
        val update = AppUpdater.newestUpdate(releases, "3.4.1")!!
        assertEquals("3.5.0", update.versionName)
        assertEquals("https://example.com/v3.5.0/BrewCurve-3.5.0.apk", update.apkUrl)
        assertEquals(42L, update.apkSize)
        assertNull(AppUpdater.newestUpdate(releases, "v3.5.0"))
    }

    @Test fun takesTheHighestVersionWhateverTheOrder() {
        val releases = "[" + listOf(
            release("v3.9.0", "a.apk"), release("v3.10.0", "b.apk"), release("v3.8.5", "c.apk"),
            release("v4.0.0", "d.apk", extra = """, "prerelease": true"""),
            release("v5.0.0", "e.apk", extra = """, "draft": true"""),
        ).joinToString() + "]"
        assertEquals("3.10.0", AppUpdater.newestUpdate(releases, "3.7.0")?.versionName)
        assertNull(AppUpdater.newestUpdate("[]", "3.7.0"))
    }

    @Test fun comparesVersionNumbers() {
        for ((current, newer) in listOf("1.0" to "1.1", "1.0.4" to "1.0.5", "1.0.9" to "1.1.0", "1.0" to "2.0", "1.9.9" to "2.0.0")) {
            assertTrue("$current to $newer", AppUpdater.isNewer(current, newer))
            assertFalse("$newer to $current", AppUpdater.isNewer(newer, current))
        }
        assertFalse(AppUpdater.isNewer("1.0.4", "1.0.4"))
    }
}

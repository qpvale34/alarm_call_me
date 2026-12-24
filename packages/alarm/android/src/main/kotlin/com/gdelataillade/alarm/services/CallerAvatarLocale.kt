package com.gdelataillade.alarm.services

import java.io.File

object CallerAvatarLocale {
    // CallerAvatarService cache filenames for the bundled WebP and legacy PNG
    // portraits. Alarms scheduled by older versions can still reference them.
    private val bundledCacheRoles = mapOf(
        "7290bc83.avatar.png" to "police",
        "6b49499.avatar.png" to "police",
        "413c9011.avatar.png" to "police",
        "6be9aaf5.avatar.png" to "soldier",
        "1baa5fb5.avatar.png" to "soldier",
        "3acb335.avatar.png" to "soldier",
    )

    fun resolve(path: String?, languageCode: String): String? {
        if (path == null) return null
        val role = when (path) {
            "assets/images/police.webp", "assets/images/police.png",
            "assets/images/police_us.webp", "assets/images/police_us.png" -> "police"
            "assets/images/soldier.webp", "assets/images/soldier.png",
            "assets/images/soldier_us.webp", "assets/images/soldier_us.png" -> "soldier"
            else -> {
                val file = File(path)
                if (file.parentFile?.name == "call_avatars") bundledCacheRoles[file.name] else null
            }
        } ?: return path

        val suffix = if (languageCode == "en") "_us" else ""
        return "assets/images/$role$suffix.webp"
    }
}

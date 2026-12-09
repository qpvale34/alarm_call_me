package com.gdelataillade.alarm.services

import com.gdelataillade.alarm.models.AlarmSettings

import android.content.Context
import io.flutter.Log
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json

const val SHARED_PREFERENCES_NAME = "AlarmSharedPreferences"

private val Context.dataStore: DataStore<Preferences> by
preferencesDataStore(SHARED_PREFERENCES_NAME)

class AlarmStorage(context: Context) {
    companion object {
        private const val TAG = "AlarmStorage"
        private const val PREFIX = "__alarm_id__"
    }

    private val dataStore = context.dataStore
    private val warningFlags = mutableMapOf<Preferences.Key<*>, Pair<String, Boolean>>()

    suspend fun saveScheduledAlarm(alarmSettings: AlarmSettings, encoded: String): Boolean =
        withContext(Dispatchers.Default) {
            val key = stringPreferencesKey("$PREFIX${alarmSettings.id}")
            val preferences = dataStore.edit { it[key] = encoded }
            warningFlags[key] = encoded to alarmSettings.warningNotificationOnKill
            hasWarning(preferences)
        }

    fun unsaveAlarm(id: Int) {
        return runBlocking {
            removeAlarm(id)
        }
    }

    suspend fun removeScheduledAlarm(id: Int): Boolean = withContext(Dispatchers.Default) {
        hasWarning(removeAlarm(id))
    }

    private suspend fun removeAlarm(id: Int): Preferences {
        val key = stringPreferencesKey("$PREFIX$id")
        val preferences = dataStore.edit { it.remove(key) }
        warningFlags.remove(key)
        return preferences
    }

    suspend fun getSavedAlarms(): List<AlarmSettings> = withContext(Dispatchers.Default) {
        dataStore.data.first().asMap().mapNotNull { (key, value) ->
            if (key.name.startsWith(PREFIX)) decodeAlarm(key, value) else null
        }
    }

    fun hasOtherScheduledAlarms(id: Int): Boolean = runBlocking {
        val currentKey = "$PREFIX$id"
        dataStore.data.first().asMap().any { (key, value) ->
            key.name != currentKey && key.name.startsWith(PREFIX) && value is String
        }
    }

    fun hasWarningNotificationOnKill(): Boolean = runBlocking {
        getSavedAlarms().any { it.warningNotificationOnKill }
    }

    private fun hasWarning(preferences: Preferences): Boolean {
        val saved = preferences.asMap()
        warningFlags.keys.retainAll(saved.keys)
        return saved.any { (key, value) ->
            if (!key.name.startsWith(PREFIX) || value !is String) return@any false
            val cached = warningFlags[key]
            if (cached != null && cached.first == value) return@any cached.second
            val warning = decodeAlarm(key, value)?.warningNotificationOnKill == true
            warningFlags[key] = value to warning
            warning
        }
    }

    private fun decodeAlarm(key: Preferences.Key<*>, value: Any): AlarmSettings? {
        if (value !is String) {
            Log.w(TAG, "Skipping non-alarm preference with key: ${key.name}")
            return null
        }
        return try {
            Json.decodeFromString<AlarmSettings>(value)
        } catch (e: Exception) {
            Log.e(TAG, "Error parsing alarm settings for key ${key.name}: ${e.message}")
            null
        }
    }
}

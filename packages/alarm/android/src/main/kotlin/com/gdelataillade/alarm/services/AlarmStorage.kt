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
    // A rolling schedule may contain hundreds of entries. Decode changed rows only.
    private val decoded = mutableMapOf<Preferences.Key<*>, Pair<String, AlarmSettings?>>()

    suspend fun saveScheduledAlarm(alarmSettings: AlarmSettings, encoded: String): List<AlarmSettings> =
        withContext(Dispatchers.Default) {
            val key = stringPreferencesKey("$PREFIX${alarmSettings.id}")
            val preferences = dataStore.edit { it[key] = encoded }
            decoded[key] = encoded to alarmSettings
            readSaved(preferences)
        }

    fun unsaveAlarm(id: Int) {
        return runBlocking {
            removeAlarm(id)
        }
    }

    suspend fun removeScheduledAlarm(id: Int): Boolean = withContext(Dispatchers.Default) {
        readSaved(removeAlarm(id)).any { it.requiresKillWarning }
    }

    private suspend fun removeAlarm(id: Int): Preferences {
        val key = stringPreferencesKey("$PREFIX$id")
        val preferences = dataStore.edit { it.remove(key) }
        decoded.remove(key)
        return preferences
    }

    suspend fun getSavedAlarms(): List<AlarmSettings> = withContext(Dispatchers.Default) {
        readSaved(dataStore.data.first())
    }

    fun hasOtherScheduledAlarms(id: Int): Boolean = runBlocking {
        val currentKey = "$PREFIX$id"
        dataStore.data.first().asMap().any { (key, value) ->
            key.name != currentKey && key.name.startsWith(PREFIX) && value is String
        }
    }

    fun hasWarningNotificationOnKill(): Boolean = runBlocking {
        getSavedAlarms().any { it.requiresKillWarning }
    }

    private fun readSaved(preferences: Preferences): List<AlarmSettings> {
        val saved = preferences.asMap()
        decoded.keys.retainAll(saved.keys)
        return saved.mapNotNull { (key, value) ->
            if (!key.name.startsWith(PREFIX) || value !is String) return@mapNotNull null
            val cached = decoded[key]
            if (cached != null && cached.first == value) return@mapNotNull cached.second
            decodeAlarm(key, value).also { decoded[key] = value to it }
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

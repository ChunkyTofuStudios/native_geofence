# WorkManager creates its Room database by reflection. Room 2.6.1, used by
# androidx.work 2.10, doesn't keep the constructor, so R8 in AGP 9 removes it and
# release builds crash at startup. Newer Room versions ship this same rule.
-keep class * extends androidx.room.RoomDatabase { void <init>(); }

# Keep Room database implementations (including WorkManager's WorkDatabase_Impl)
# which are instantiated via reflection by Room.getGeneratedImplementation().
-keep class * extends androidx.room.RoomDatabase {
    <init>();
}
-keep class androidx.work.impl.WorkDatabase_Impl {
    <init>();
}

# Keep WorkManager ListenableWorker / CoroutineWorker subclasses and constructors
# instantiated via reflection by WorkerFactory.
-keep class * extends androidx.work.ListenableWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
-keep class com.oeditus.mammoth.NotificationPollWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}

# Keep AndroidX App Startup initializers instantiated via reflection.
-keep class * extends androidx.startup.Initializer {
    <init>();
}

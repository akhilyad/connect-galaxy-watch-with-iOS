// Google's checker for watch faces and everything it needs. Used by faces/build.sh, never part of the app.
plugins { java }

dependencies { runtimeOnly("com.google.android.wearable.watchface.validator:validator-push-cli:1.0.0-alpha09") }

tasks.register<Sync>("jars") { from(configurations.runtimeClasspath); into(layout.buildDirectory.dir("jars")) }

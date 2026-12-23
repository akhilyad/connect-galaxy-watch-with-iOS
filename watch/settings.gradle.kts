pluginManagement { repositories { google(); mavenCentral(); gradlePluginPortal() } }
dependencyResolutionManagement {
    repositories {
        google(); mavenCentral()
        maven("https://jitpack.io") { content { includeGroup("com.github.xgouchet") } }   // needed by the watch face checker only
    }
}
rootProject.name = "watchlink"
include(":app", ":facecheck")

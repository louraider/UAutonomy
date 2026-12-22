// Лише для CI. repo.maven.apache.org обмежує спільні адреси GitHub Actions
// і відповідає 429, через що збірка APK падала навіть після трьох спроб.
// Беремо ті самі файли з офіційного дзеркала Maven Central на Google Cloud:
// https://storage-download.googleapis.com/maven-central/index.html
val mirror = "https://maven-central.storage-download.googleapis.com/maven2/"

fun RepositoryHandler.useMirror() =
    withType<MavenArtifactRepository>().configureEach {
        if (url.host == "repo.maven.apache.org") setUrl(mirror)
    }

beforeSettings {
    pluginManagement.repositories {
        // Перед gradlePluginPortal(): він сам пересилає запити до Maven Central.
        maven(mirror)
        google()
        gradlePluginPortal()
        useMirror()
    }
    @Suppress("UnstableApiUsage")
    dependencyResolutionManagement.repositories.useMirror()
}

allprojects {
    buildscript.repositories.useMirror()
    repositories.useMirror()
}

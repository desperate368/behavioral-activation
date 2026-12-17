pluginManagement {
    val flutterSdkPath =
        run {
            val properties = java.util.Properties()
            file("local.properties").inputStream().use { properties.load(it) }
            val flutterSdkPath = properties.getProperty("flutter.sdk")
            require(flutterSdkPath != null) { "flutter.sdk not set in local.properties" }
            flutterSdkPath
        }

    includeBuild("$flutterSdkPath/packages/flutter_tools/gradle")

    repositories {
        // 国内 Maven 镜像放在最前面。
        //
        // 为什么必须配：官方源（dl.google.com / repo.maven.apache.org）在国内
        // 经常连到一半被掐断，Gradle 的 HTTP 客户端会**卡在 CLOSE-WAIT**，
        // 表现为「构建跑了几十分钟没动静、build 目录也不长」。
        // 实测阿里云镜像 0.03 秒返回，官方源 1.19 秒甚至超时。
        // 官方源保留在后面当兜底（万一镜像缺某个包）。
        maven { url = uri("https://maven.aliyun.com/repository/google") }
        maven { url = uri("https://maven.aliyun.com/repository/public") }
        maven { url = uri("https://maven.aliyun.com/repository/gradle-plugin") }
        google()
        mavenCentral()
        gradlePluginPortal()
    }
}

plugins {
    id("dev.flutter.flutter-plugin-loader") version "1.0.0"
    id("com.android.application") version "9.3.1" apply false
    id("org.jetbrains.kotlin.android") version "2.4.20" apply false
}

include(":app")

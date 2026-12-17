#!/usr/bin/env bash
# Source this file: `source scripts/env.sh` — pins toolchain for this repo on macOS/Homebrew.
# JDK 17 is used by Flutter/Gradle (set once via `flutter config --jdk-dir`, see setup.sh).
# The latest JDK (>=25) is JAVA_HOME because firebase-tools emulators require it.
export KS_GRADLE_JDK="/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home"
export JAVA_HOME="/opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home"
export ANDROID_HOME="/opt/homebrew/share/android-commandlinetools"
export ANDROID_SDK_ROOT="$ANDROID_HOME"
export PATH="/opt/homebrew/opt/node@24/bin:$JAVA_HOME/bin:$ANDROID_HOME/platform-tools:$ANDROID_HOME/emulator:$HOME/.pub-cache/bin:$PATH"

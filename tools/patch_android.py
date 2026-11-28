#!/usr/bin/env python3
"""把 Flutter 官方模板生成的 android/ 工程改成「安徒生」的配置。

用法（在仓库根目录）：
    flutter create --org com.wokaotianshi --project-name jgcjplayer --platforms=android .skel
    cp -r .skel/android ./android && rm -rf .skel
    python3 tools/patch_android.py

只做确定性替换；重复执行安全（幂等）。
"""
import os
import re
import shutil
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ANDROID = os.path.join(ROOT, "android")

APP_ID = "com.wokaotianshi.jgcjplayer"
APP_LABEL = "安徒生"
PERMISSIONS = """    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE" />
    <uses-permission android:name="android.permission.WAKE_LOCK" />
    <uses-permission android:name="android.permission.FOREGROUND_SERVICE" />
"""


def read(path):
    with open(path, "r", encoding="utf-8") as f:
        return f.read()


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def find_gradle():
    for name in ("build.gradle.kts", "build.gradle"):
        p = os.path.join(ANDROID, "app", name)
        if os.path.exists(p):
            return p
    sys.exit("找不到 android/app/build.gradle(.kts)，先运行 flutter create 生成 android/ 目录")


def patch_gradle(path):
    text = read(path)
    kts = path.endswith(".kts")

    # applicationId / namespace：确保与包名一致
    text = re.sub(r'applicationId\s*=\s*"[^"]*"', f'applicationId = "{APP_ID}"', text)
    text = re.sub(r'namespace\s*=\s*"[^"]*"', f'namespace = "{APP_ID}"', text)
    text = re.sub(r'applicationId\s+"[^"]*"', f'applicationId "{APP_ID}"', text)
    text = re.sub(r'namespace\s+"[^"]*"', f'namespace "{APP_ID}"', text)

    # minSdk 24（media_kit 原生库硬要求）
    text = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = 24", text)
    text = re.sub(r"minSdkVersion\s+flutter\.minSdkVersion", "minSdkVersion 24", text)
    if "minSdk" not in text:
        text = text.replace("defaultConfig {", "defaultConfig {\n        minSdk = 24", 1)

    # abiFilters：只打主流 ABI，减小包体
    if "abiFilters" not in text:
        ndk_block = (
            '        ndk { abiFilters.addAll(listOf("arm64-v8a", "armeabi-v7a")) }\n'
            if kts
            else '        ndk { abiFilters "arm64-v8a", "armeabi-v7a" }\n'
        )
        text = text.replace("defaultConfig {", "defaultConfig {\n" + ndk_block, 1)

    # 固定签名：signing/antusheng.p12，保证各版本能覆盖安装
    if "signingConfigs {" not in text and kts:
        sign_block = '''
    signingConfigs {
        create("release") {
            storeFile = file("../../signing/antusheng.p12")
            storeType = "PKCS12"
            storePassword = "antusheng2026"
            keyAlias = "antusheng"
            keyPassword = "antusheng2026"
        }
    }
'''
        text = text.replace("android {", "android {" + sign_block, 1)

    if kts:
        text = text.replace('signingConfig = signingConfigs.getByName("debug")',
                            'signingConfig = signingConfigs.getByName("release")')
        if 'signingConfig = signingConfigs.getByName("release")' not in text:
            text = text.replace("release {", 'release {\n            signingConfig = signingConfigs.getByName("release")', 1)
    else:
        text = text.replace("signingConfig signingConfigs.debug", "signingConfig signingConfigs.release")
        if "signingConfigs {" not in text:
            text = text.replace("android {", 'android {\n    signingConfigs {\n        release {\n            storeFile file("../../signing/antusheng.p12")\n            storeType "PKCS12"\n            storePassword "antusheng2026"\n            keyAlias "antusheng"\n            keyPassword "antusheng2026"\n        }\n    }', 1)

    write(path, text)
    print("patched", path)


def patch_manifest():
    p = os.path.join(ANDROID, "app", "src", "main", "AndroidManifest.xml")
    text = read(p)

    text = re.sub(r'android:label="[^"]*"', f'android:label="{APP_LABEL}"', text)

    if "android.permission.INTERNET" not in text:
        text = text.replace("<application", PERMISSIONS + "\n    <application", 1)

    if "usesCleartextTraffic" not in text:
        text = re.sub(
            r"<application\b",
            '<application\n        android:usesCleartextTraffic="true"\n        android:networkSecurityConfig="@xml/network_security_config"',
            text,
            count=1,
        )

    write(p, text)
    print("patched", p)


def patch_network_config():
    p = os.path.join(ANDROID, "app", "src", "main", "res", "xml", "network_security_config.xml")
    write(
        p,
        """<?xml version="1.0" encoding="utf-8"?>
<network-security-config>
    <!-- 采集站大量使用 http / 自签证书，全部放行（仅用于读取公开片单） -->
    <base-config cleartextTrafficPermitted="true">
        <trust-anchors>
            <certificates src="system" />
            <certificates src="user" />
        </trust-anchors>
    </base-config>
</network-security-config>
""",
    )
    print("wrote", p)


def patch_gradle_properties():
    p = os.path.join(ANDROID, "gradle.properties")
    text = read(p) if os.path.exists(p) else ""
    if "org.gradle.jvmargs" not in text:
        text += "\norg.gradle.jvmargs=-Xmx4G -XX:MaxMetaspaceSize=2G -XX:+HeapDumpOnOutOfMemoryError\n"
    if "org.gradle.configuration-cache" not in text:
        text += "org.gradle.configuration-cache=false\n"
    write(p, text)
    print("patched", p)


def patch_splash():
    for rel in ("drawable/launch_background.xml", "drawable-v21/launch_background.xml"):
        p = os.path.join(ANDROID, "app", "src", "main", "res", rel)
        if not os.path.exists(p):
            continue
        text = read(p)
        text = text.replace("@android:color/white", "@android:color/black")
        write(p, text)
        print("patched", p)


def patch_styles():
    for rel in ("values/styles.xml", "values-night/styles.xml"):
        p = os.path.join(ANDROID, "app", "src", "main", "res", rel)
        if not os.path.exists(p):
            continue
        text = read(p)
        text = text.replace("@android:style/Theme.Light.NoTitleBar", "@android:style/Theme.Black.NoTitleBar")
        write(p, text)
        print("patched", p)


def patch_icons():
    icon_dir = os.path.join(ROOT, "assets", "icon")
    mapping = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    for folder, size in mapping.items():
        src = os.path.join(icon_dir, f"ic_launcher_{size}.png")
        if not os.path.exists(src):
            continue
        dst = os.path.join(ANDROID, "app", "src", "main", "res", folder)
        os.makedirs(dst, exist_ok=True)
        shutil.copyfile(src, os.path.join(dst, "ic_launcher.png"))
        print("icon:", folder)


def main():
    if not os.path.isdir(ANDROID):
        sys.exit("没有 android/ 目录，先 flutter create 生成")
    patch_gradle(find_gradle())
    patch_manifest()
    patch_network_config()
    patch_gradle_properties()
    patch_splash()
    patch_styles()
    patch_icons()
    print("done.")


if __name__ == "__main__":
    main()

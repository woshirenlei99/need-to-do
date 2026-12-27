#!/usr/bin/env python3
"""Regenerate the checked-in DayFlow.xcodeproj after adding or removing files.

Usage:  python3 tools/generate_xcodeproj.py

The project deliberately uses classic PBX groups/file references (objectVersion
56) so it opens in Xcode 15 as well as Xcode 16 and later. No third-party
tools or packages are required.
"""

from __future__ import annotations

import hashlib
from pathlib import Path


ROOT = Path(__file__).resolve().parent.parent
PROJECT_NAME = "DayFlow"
APP_NAME = "DayFlow"
TEST_NAME = "DayFlowTests"
BUNDLE_ID = "com.personal.dayflow"


def oid(key: str) -> str:
    """Stable 24-character uppercase hex identifier for an object."""
    return hashlib.md5(key.encode("utf-8")).hexdigest()[:24].upper()


def quote(value: object) -> str:
    text = str(value)
    text = (
        text.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\n", "\\n")
        .replace("\t", "\\t")
    )
    return f'"{text}"'


def setting(value: object) -> str:
    """Build setting values are strings, unless already a raw plist literal."""
    if isinstance(value, Raw):
        return value.text
    return quote(value)


class Raw:
    def __init__(self, text: str) -> None:
        self.text = text


def hash_key(path: Path) -> str:
    return path.relative_to(ROOT).as_posix()


def collect_files(directory: Path, extensions: tuple[str, ...]) -> list[Path]:
    if not directory.exists():
        return []
    return sorted(
        (
            path
            for path in directory.rglob("*")
            if path.is_file()
            and path.name != ".DS_Store"
            and (path.suffix in extensions or path.name in extensions)
        ),
        key=lambda p: p.relative_to(directory).as_posix(),
    )


app_swift = collect_files(ROOT / "DayFlow", (".swift",))
test_swift = collect_files(ROOT / "DayFlowTests", (".swift",))
asset_catalog = ROOT / "DayFlow" / "Resources" / "Assets.xcassets"
entitlements = ROOT / "DayFlow" / "DayFlow.entitlements"

projects = []
app_target_id = oid("target:app")
test_target_id = oid("target:tests")
project_id = oid("project")
main_group_id = oid("group:main")
products_group_id = oid("group:products")
app_product_ref = oid("product:app")
test_product_ref = oid("product:tests")
app_sources_phase = oid("phase:app:sources")
app_frameworks_phase = oid("phase:app:frameworks")
app_resources_phase = oid("phase:app:resources")
test_sources_phase = oid("phase:tests:sources")
test_frameworks_phase = oid("phase:tests:frameworks")
test_resources_phase = oid("phase:tests:resources")
test_dependency_id = oid("dependency:tests")
test_proxy_id = oid("proxy:tests")
project_config_list_id = oid("configlist:project")
app_config_list_id = oid("configlist:app")
test_config_list_id = oid("configlist:tests")

# relative file path -> (file-ref ID, display name)
file_refs: dict[str, tuple[str, str]] = {}
for path in app_swift:
    rel = path.relative_to(ROOT).as_posix()
    file_refs[rel] = (oid(f"fileref:{rel}"), path.name)
for path in test_swift:
    rel = path.relative_to(ROOT).as_posix()
    file_refs[rel] = (oid(f"fileref:{rel}"), path.name)
if asset_catalog.exists():
    rel = asset_catalog.relative_to(ROOT).as_posix()
    file_refs[rel] = (oid(f"fileref:{rel}"), asset_catalog.name)
if entitlements.exists():
    rel = entitlements.relative_to(ROOT).as_posix()
    file_refs[rel] = (oid(f"fileref:{rel}"), entitlements.name)


def group_tree(directory: Path, group_key: str | None = None) -> str:
    """Return the ID of a PBXGroup mirroring a real directory."""
    rel = directory.relative_to(ROOT).as_posix()
    gid = oid(f"group:{group_key or rel}")
    children: list[str] = []
    direct_files = sorted(
        (
            path
            for path in directory.iterdir()
            if (path.is_file() or path.name == "Assets.xcassets")
            and (path.suffix in (".swift", ".entitlements")
                 or path.name == "Assets.xcassets")
            and path.relative_to(ROOT).as_posix() in file_refs
        ),
        key=lambda p: p.name,
    )
    subdirs = sorted(
        (
            path
            for path in directory.iterdir()
            if path.is_dir() and path.name != "Assets.xcassets"
        ),
        key=lambda p: p.name,
    )
    for path in direct_files:
        child_rel = path.relative_to(ROOT).as_posix()
        fid, _ = file_refs[child_rel]
        children.append(f"\t\t\t\t{fid} /* {path.name} */,")
    for path in subdirs:
        child_id = group_tree(path)
        children.append(f"\t\t\t\t{child_id} /* {path.name} */,")
    display = directory.name
    name_line = f"\t\t\tname = {quote(display)};\n" if group_key else ""
    path_line = f"\t\t\tpath = {quote(display)};\n"
    projects.append(
        f"\t\t{gid} /* {display} */ = {{\n"
        f"\t\t\tisa = PBXGroup;\n"
        "\t\t\tchildren = (\n"
        + ("\n".join(children) + "\n" if children else "")
        + "\t\t\t);\n"
        + name_line
        + path_line
        + '\t\t\tsourceTree = "<group>";\n'
        "\t\t};\n"
    )
    return gid


app_group_id = group_tree(ROOT / "DayFlow")
test_group_id = (
    group_tree(ROOT / "DayFlowTests") if (ROOT / "DayFlowTests").exists() else None
)

# Build files
build_files: list[tuple[str, str, str, str]] = []  # id, name, phase, file ref
for path in app_swift:
    rel = path.relative_to(ROOT).as_posix()
    fid, _ = file_refs[rel]
    build_files.append((oid(f"build:app:{rel}"), path.name, "Sources", fid))
for path in test_swift:
    rel = path.relative_to(ROOT).as_posix()
    fid, _ = file_refs[rel]
    build_files.append((oid(f"build:tests:{rel}"), path.name, "Sources", fid))
if asset_catalog.exists():
    rel = asset_catalog.relative_to(ROOT).as_posix()
    fid, _ = file_refs[rel]
    build_files.append((oid(f"build:app:{rel}"), asset_catalog.name, "Resources", fid))


def phase_files(phase: str, file_refs_subset: set[str]) -> str:
    rows = []
    for bid, name, bphase, fid in build_files:
        # Determine membership by the file ref's relative path group below.
        if bphase == phase and fid in file_refs_subset:
            rows.append(f"\t\t\t\t{bid} /* {name} in {phase} */,")
    return "\n".join(rows)


app_ref_ids = {file_refs[p.relative_to(ROOT).as_posix()][0] for p in app_swift}
test_ref_ids = {file_refs[p.relative_to(ROOT).as_posix()][0] for p in test_swift}
if asset_catalog.exists():
    app_ref_ids.add(file_refs[asset_catalog.relative_to(ROOT).as_posix()][0])


def build_file_section() -> str:
    rows = []
    for bid, name, phase, fid in build_files:
        rows.append(
            f"\t\t{bid} /* {name} in {phase} */ = {{isa = PBXBuildFile; "
            f"fileRef = {fid} /* {name} */; }};"
        )
    return "\n".join(rows)


def file_reference_section() -> str:
    rows: list[str] = []
    for rel, (fid, display) in sorted(file_refs.items()):
        path = ROOT / rel
        if path.suffix == ".swift":
            file_type = "sourcecode.swift"
        elif path.name == "Assets.xcassets":
            file_type = "folder.assetcatalog"
        elif path.suffix == ".entitlements":
            file_type = "text.plist.entitlements"
        else:
            file_type = "text"
        rows.append(
            f"\t\t{fid} /* {display} */ = {{isa = PBXFileReference; "
            f"lastKnownFileType = {file_type}; path = {quote(display)}; "
            'sourceTree = "<group>"; };'
        )
    rows.append(
        f"\t\t{app_product_ref} /* {APP_NAME}.app */ = {{isa = PBXFileReference; "
        "explicitFileType = wrapper.application; includeInIndex = 0; "
        f"path = {quote(APP_NAME + '.app')}; sourceTree = BUILT_PRODUCTS_DIR; }};"
    )
    rows.append(
        f"\t\t{test_product_ref} /* {TEST_NAME}.xctest */ = {{isa = PBXFileReference; "
        "explicitFileType = wrapper.cfbundle; includeInIndex = 0; "
        f"path = {quote(TEST_NAME + '.xctest')}; sourceTree = BUILT_PRODUCTS_DIR; }};"
    )
    return "\n".join(rows)


def group_section() -> str:
    rows = list(projects)
    rows.append(
        f"\t\t{main_group_id} = {{\n"
        "\t\t\tisa = PBXGroup;\n"
        "\t\t\tchildren = (\n"
        f"\t\t\t\t{app_group_id} /* DayFlow */,\n"
        + (f"\t\t\t\t{test_group_id} /* DayFlowTests */,\n" if test_group_id else "")
        + f"\t\t\t\t{products_group_id} /* Products */,\n"
        "\t\t\t);\n"
        '\t\t\tsourceTree = "<group>";\n'
        "\t\t};\n"
    )
    rows.append(
        f"\t\t{products_group_id} /* Products */ = {{\n"
        "\t\t\tisa = PBXGroup;\n"
        "\t\t\tchildren = (\n"
        f"\t\t\t\t{app_product_ref} /* {APP_NAME}.app */,\n"
        f"\t\t\t\t{test_product_ref} /* {TEST_NAME}.xctest */,\n"
        "\t\t\t);\n"
        "\t\t\tname = Products;\n"
        '\t\t\tsourceTree = "<group>";\n'
        "\t\t};\n"
    )
    return "\n".join(rows)


def build_configurations() -> str:
    shared_debug: list[tuple[str, object]] = [
        ("ALWAYS_SEARCH_USER_PATHS", "NO"),
        ("CLANG_ANALYZER_NONNULL", "YES"),
        ("CLANG_CXX_LANGUAGE_STANDARD", '"gnu++20"'),
        ("CLANG_ENABLE_MODULES", "YES"),
        ("CLANG_ENABLE_OBJC_ARC", "YES"),
        ("CLANG_ENABLE_OBJC_WEAK", "YES"),
        ("COPY_PHASE_STRIP", "NO"),
        ("DEBUG_INFORMATION_FORMAT", "dwarf"),
        ("ENABLE_STRICT_OBJC_MSGSEND", "YES"),
        ("ENABLE_TESTABILITY", "YES"),
        ("ENABLE_USER_SCRIPT_SANDBOXING", "YES"),
        ("GCC_C_LANGUAGE_STANDARD", "gnu17"),
        ("GCC_DYNAMIC_NO_PIC", "NO"),
        ("GCC_NO_COMMON_BLOCKS", "YES"),
        ("GCC_OPTIMIZATION_LEVEL", "0"),
        ("GCC_PREPROCESSOR_DEFINITIONS", Raw('("DEBUG=1", "$(inherited)")')),
        ("GCC_WARN_64_TO_32_BIT_CONVERSION", "YES"),
        ("GCC_WARN_ABOUT_RETURN_TYPE", "YES_ERROR"),
        ("GCC_WARN_UNDECLARED_SELECTOR", "YES"),
        ("GCC_WARN_UNINITIALIZED_AUTOS", "YES_AGGRESSIVE"),
        ("GCC_WARN_UNUSED_FUNCTION", "YES"),
        ("GCC_WARN_UNUSED_VARIABLE", "YES"),
        ("IPHONEOS_DEPLOYMENT_TARGET", "17.0"),
        ("MTL_ENABLE_DEBUG_INFO", "INCLUDE_SOURCE"),
        ("MTL_FAST_MATH", "YES"),
        ("ONLY_ACTIVE_ARCH", "YES"),
        ("SDKROOT", "iphoneos"),
        ("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "DEBUG"),
        ("SWIFT_OPTIMIZATION_LEVEL", '"-Onone"'),
        ("SWIFT_STRICT_CONCURRENCY", "minimal"),
        ("SWIFT_VERSION", "5.0"),
    ]
    shared_release: list[tuple[str, object]] = [
        ("ALWAYS_SEARCH_USER_PATHS", "NO"),
        ("CLANG_ANALYZER_NONNULL", "YES"),
        ("CLANG_CXX_LANGUAGE_STANDARD", '"gnu++20"'),
        ("CLANG_ENABLE_MODULES", "YES"),
        ("CLANG_ENABLE_OBJC_ARC", "YES"),
        ("CLANG_ENABLE_OBJC_WEAK", "YES"),
        ("COPY_PHASE_STRIP", "NO"),
        ("DEBUG_INFORMATION_FORMAT", '"dwarf-with-dsym"'),
        ("ENABLE_NS_ASSERTIONS", "NO"),
        ("ENABLE_STRICT_OBJC_MSGSEND", "YES"),
        ("ENABLE_USER_SCRIPT_SANDBOXING", "YES"),
        ("GCC_C_LANGUAGE_STANDARD", "gnu17"),
        ("GCC_NO_COMMON_BLOCKS", "YES"),
        ("GCC_WARN_64_TO_32_BIT_CONVERSION", "YES"),
        ("GCC_WARN_ABOUT_RETURN_TYPE", "YES_ERROR"),
        ("GCC_WARN_UNDECLARED_SELECTOR", "YES"),
        ("GCC_WARN_UNINITIALIZED_AUTOS", "YES_AGGRESSIVE"),
        ("GCC_WARN_UNUSED_FUNCTION", "YES"),
        ("GCC_WARN_UNUSED_VARIABLE", "YES"),
        ("IPHONEOS_DEPLOYMENT_TARGET", "17.0"),
        ("MTL_ENABLE_DEBUG_INFO", "NO"),
        ("MTL_FAST_MATH", "YES"),
        ("SDKROOT", "iphoneos"),
        ("SWIFT_COMPILATION_MODE", "wholemodule"),
        ("SWIFT_OPTIMIZATION_LEVEL", '"-O"'),
        ("SWIFT_STRICT_CONCURRENCY", "minimal"),
        ("SWIFT_VERSION", "5.0"),
        ("VALIDATE_PRODUCT", "YES"),
    ]
    app_settings: list[tuple[str, object]] = [
        ("ASSETCATALOG_COMPILER_APPICON_NAME", "AppIcon"),
        ("ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME", "AccentColor"),
        ("CODE_SIGN_ENTITLEMENTS", "DayFlow/DayFlow.entitlements"),
        ("CODE_SIGN_STYLE", "Automatic"),
        ("CURRENT_PROJECT_VERSION", "1"),
        ("DEVELOPMENT_LANGUAGE", "zh-Hans"),
        ("ENABLE_PREVIEWS", "YES"),
        ("GENERATE_INFOPLIST_FILE", "YES"),
        ("INFOPLIST_KEY_CFBundleDisplayName", "日序"),
        ("INFOPLIST_KEY_ITSAppUsesNonExemptEncryption", "NO"),
        ("INFOPLIST_KEY_LSApplicationCategoryType", "public.app-category.productivity"),
        (
            "INFOPLIST_KEY_NSCalendarsFullAccessUsageDescription",
            "用于查看所选日期的日历事项，帮助你在安排任务时避开冲突。",
        ),
        (
            "INFOPLIST_KEY_NSCalendarsUsageDescription",
            "用于查看所选日期的日历事项，帮助你在安排任务时避开冲突。",
        ),
        (
            "INFOPLIST_KEY_NSMicrophoneUsageDescription",
            "用于录制语音，并发送到 Groq Whisper 转写为文字以创建日程任务。",
        ),
        ("INFOPLIST_KEY_UIApplicationSceneManifest_Generation", "YES"),
        ("INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents", "YES"),
        ("INFOPLIST_KEY_UIBackgroundModes", "remote-notification"),
        ("INFOPLIST_KEY_UILaunchScreen_Generation", "YES"),
        ("INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone", "UIInterfaceOrientationPortrait"),
        ("LD_RUNPATH_SEARCH_PATHS", Raw('("$(inherited)", "@executable_path/Frameworks")')),
        ("MARKETING_VERSION", "1.0"),
        ("PRODUCT_BUNDLE_IDENTIFIER", BUNDLE_ID),
        ("PRODUCT_NAME", "$(TARGET_NAME)"),
        ("SUPPORTED_PLATFORMS", "iphoneos iphonesimulator"),
        ("SUPPORTS_MACCATALYST", "NO"),
        ("SUPPORTS_MAC_DESIGNED_FOR_IPHONE_IPAD", "NO"),
        ("SWIFT_EMIT_LOC_STRINGS", "YES"),
        ("SWIFT_VERSION", "5.0"),
        ("TARGETED_DEVICE_FAMILY", "1"),
    ]
    test_settings: list[tuple[str, object]] = [
        ("BUNDLE_LOADER", "$(TEST_HOST)"),
        ("CODE_SIGN_STYLE", "Automatic"),
        ("CURRENT_PROJECT_VERSION", "1"),
        ("GENERATE_INFOPLIST_FILE", "YES"),
        ("IPHONEOS_DEPLOYMENT_TARGET", "17.0"),
        ("MARKETING_VERSION", "1.0"),
        ("PRODUCT_BUNDLE_IDENTIFIER", f"{BUNDLE_ID}.tests"),
        ("PRODUCT_NAME", "$(TARGET_NAME)"),
        ("SUPPORTED_PLATFORMS", "iphoneos iphonesimulator"),
        ("SWIFT_VERSION", "5.0"),
        ("TARGETED_DEVICE_FAMILY", "1"),
        ("TEST_HOST", "$(BUILT_PRODUCTS_DIR)/DayFlow.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/DayFlow"),
    ]

    def config(cid: str, name: str, values: list[tuple[str, object]]) -> str:
        body = "\n".join(
            f"\t\t\t\t{key} = {setting(value)};" for key, value in values
        )
        return (
            f"\t\t{cid} /* {name} */ = {{\n"
            "\t\t\tisa = XCBuildConfiguration;\n"
            "\t\t\tbuildSettings = {\n"
            f"{body}\n"
            "\t\t\t};\n"
            f"\t\t\tname = {name};\n"
            "\t\t};\n"
        )

    rows = [
        config(oid("config:project:debug"), "Debug", shared_debug),
        config(oid("config:project:release"), "Release", shared_release),
        config(oid("config:app:debug"), "Debug", app_settings),
        config(oid("config:app:release"), "Release", app_settings),
        config(oid("config:tests:debug"), "Debug", test_settings),
        config(oid("config:tests:release"), "Release", test_settings),
    ]
    return "\n".join(rows)


def configuration_lists() -> str:
    def cl(cid: str, debug: str, release: str) -> str:
        return (
            f"\t\t{cid} = {{\n"
            "\t\t\tisa = XCConfigurationList;\n"
            "\t\t\tbuildConfigurations = (\n"
            f"\t\t\t\t{oid(debug)} /* Debug */,\n"
            f"\t\t\t\t{oid(release)} /* Release */,\n"
            "\t\t\t);\n"
            "\t\t\tdefaultConfigurationIsVisible = 0;\n"
            "\t\t\tdefaultConfigurationName = Release;\n"
            "\t\t};\n"
        )

    return "\n".join(
        [
            cl(project_config_list_id, "config:project:debug", "config:project:release"),
            cl(app_config_list_id, "config:app:debug", "config:app:release"),
            cl(test_config_list_id, "config:tests:debug", "config:tests:release"),
        ]
    )


def native_targets() -> str:
    return "\n".join(
        [
            f"\t\t{app_target_id} /* {APP_NAME} */ = {{\n"
            "\t\t\tisa = PBXNativeTarget;\n"
            "\t\t\tbuildConfigurationList = " + app_config_list_id + ";\n"
            "\t\t\tbuildPhases = (\n"
            f"\t\t\t\t{app_sources_phase} /* Sources */,\n"
            f"\t\t\t\t{app_frameworks_phase} /* Frameworks */,\n"
            f"\t\t\t\t{app_resources_phase} /* Resources */,\n"
            "\t\t\t);\n"
            "\t\t\tbuildRules = (\n\t\t\t);\n"
            "\t\t\tdependencies = (\n\t\t\t);\n"
            "\t\t\tname = DayFlow;\n"
            "\t\t\tproductName = DayFlow;\n"
            f"\t\t\tproductReference = {app_product_ref} /* DayFlow.app */;\n"
            '\t\t\tproductType = "com.apple.product-type.application";\n'
            "\t\t};\n",
            f"\t\t{test_target_id} /* {TEST_NAME} */ = {{\n"
            "\t\t\tisa = PBXNativeTarget;\n"
            "\t\t\tbuildConfigurationList = " + test_config_list_id + ";\n"
            "\t\t\tbuildPhases = (\n"
            f"\t\t\t\t{test_sources_phase} /* Sources */,\n"
            f"\t\t\t\t{test_frameworks_phase} /* Frameworks */,\n"
            f"\t\t\t\t{test_resources_phase} /* Resources */,\n"
            "\t\t\t);\n"
            "\t\t\tbuildRules = (\n\t\t\t);\n"
            "\t\t\tdependencies = (\n"
            f"\t\t\t\t{test_dependency_id} /* PBXTargetDependency */,\n"
            "\t\t\t);\n"
            "\t\t\tname = DayFlowTests;\n"
            "\t\t\tproductName = DayFlowTests;\n"
            f"\t\t\tproductReference = {test_product_ref} /* DayFlowTests.xctest */;\n"
            '\t\t\tproductType = "com.apple.product-type.bundle.unit-test";\n'
            "\t\t};\n",
        ]
    )


def project_section() -> str:
    return (
        f"\t\t{project_id} /* Project object */ = {{\n"
        "\t\t\tisa = PBXProject;\n"
        "\t\t\tattributes = {\n"
        "\t\t\t\tBuildIndependentTargetsInParallel = 1;\n"
        "\t\t\t\tLastSwiftUpdateCheck = 1540;\n"
        "\t\t\t\tLastUpgradeCheck = 1540;\n"
        "\t\t\t\tTargetAttributes = {\n"
        f"\t\t\t\t\t{app_target_id} = {{\n"
        "\t\t\t\t\t\tCreatedOnToolsVersion = 15.4;\n"
        "\t\t\t\t\t\tSystemCapabilities = {\n"
        "\t\t\t\t\t\t\tcom.apple.BackgroundModes = {\n"
        "\t\t\t\t\t\t\t\tenabled = 1;\n"
        "\t\t\t\t\t\t\t};\n"
        "\t\t\t\t\t\t\tcom.apple.Push = {\n"
        "\t\t\t\t\t\t\t\tenabled = 1;\n"
        "\t\t\t\t\t\t\t};\n"
        "\t\t\t\t\t\t\tcom.apple.iCloud = {\n"
        "\t\t\t\t\t\t\t\tenabled = 1;\n"
        "\t\t\t\t\t\t\t};\n"
        "\t\t\t\t\t\t};\n"
        "\t\t\t\t\t};\n"
        f"\t\t\t\t\t{test_target_id} = {{\n"
        "\t\t\t\t\t\tCreatedOnToolsVersion = 15.4;\n"
        f"\t\t\t\t\t\tTestTargetID = {app_target_id};\n"
        "\t\t\t\t\t};\n"
        "\t\t\t\t};\n"
        "\t\t\t};\n"
        f"\t\t\tbuildConfigurationList = {project_config_list_id} /* Build configuration list for PBXProject \"DayFlow\" */;\n"
        '\t\t\tcompatibilityVersion = "Xcode 14.0";\n'
        '\t\t\tdevelopmentRegion = "zh-Hans";\n'
        "\t\t\thasScannedForEncodings = 0;\n"
        "\t\t\tknownRegions = (\n"
        "\t\t\t\t\"zh-Hans\",\n"
        "\t\t\t\tBase,\n"
        "\t\t\t);\n"
        f"\t\t\tmainGroup = {main_group_id};\n"
        f"\t\t\tproductRefGroup = {products_group_id} /* Products */;\n"
        '\t\t\tprojectDirPath = "";\n'
        '\t\t\tprojectRoot = "";\n'
        "\t\t\ttargets = (\n"
        f"\t\t\t\t{app_target_id} /* DayFlow */,\n"
        f"\t\t\t\t{test_target_id} /* DayFlowTests */,\n"
        "\t\t\t);\n"
        "\t\t};\n"
    )


def make_pbxproj() -> str:
    # Build file section needs the map above, which must be built before calling
    # this function. It is already populated at module import time.
    return (
        "// !$*UTF8*$!\n{\n"
        "\tarchiveVersion = 1;\n"
        "\tclasses = {\n\t};\n"
        "\tobjectVersion = 56;\n"
        "\tobjects = {\n\n"
        "/* Begin PBXBuildFile section */\n"
        + build_file_section()
        + "\n/* End PBXBuildFile section */\n\n"
        "/* Begin PBXContainerItemProxy section */\n"
        f"\t\t{test_proxy_id} /* PBXContainerItemProxy */ = {{\n"
        "\t\t\tisa = PBXContainerItemProxy;\n"
        f"\t\t\tcontainerPortal = {project_id} /* Project object */;\n"
        "\t\t\tproxyType = 1;\n"
        f"\t\t\tremoteGlobalIDString = {app_target_id};\n"
        "\t\t\tremoteInfo = DayFlow;\n"
        "\t\t};\n"
        "/* End PBXContainerItemProxy section */\n\n"
        "/* Begin PBXFileReference section */\n"
        + file_reference_section()
        + "\n/* End PBXFileReference section */\n\n"
        "/* Begin PBXFrameworksBuildPhase section */\n"
        f"\t\t{app_frameworks_phase} /* Frameworks */ = {{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }};\n"
        f"\t\t{test_frameworks_phase} /* Frameworks */ = {{isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }};\n"
        "/* End PBXFrameworksBuildPhase section */\n\n"
        "/* Begin PBXGroup section */\n"
        + group_section()
        + "/* End PBXGroup section */\n\n"
        "/* Begin PBXNativeTarget section */\n"
        + native_targets()
        + "/* End PBXNativeTarget section */\n\n"
        "/* Begin PBXProject section */\n"
        + project_section()
        + "/* End PBXProject section */\n\n"
    )


def build_resource_phase_only() -> str:
    # Kept separate from build_phase_section to make section order explicit.
    return (
        "/* Begin PBXResourcesBuildPhase section */\n"
        f"\t\t{app_resources_phase} /* Resources */ = {{\n"
        "\t\t\tisa = PBXResourcesBuildPhase;\n"
        "\t\t\tbuildActionMask = 2147483647;\n"
        "\t\t\tfiles = (\n"
        + (phase_files("Resources", app_ref_ids) + "\n" if phase_files("Resources", app_ref_ids) else "")
        + "\t\t\t);\n"
        "\t\t\trunOnlyForDeploymentPostprocessing = 0;\n"
        "\t\t};\n"
        f"\t\t{test_resources_phase} /* Resources */ = {{isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; }};\n"
        "/* End PBXResourcesBuildPhase section */\n\n"
    )


def sources_phase_section() -> str:
    return (
        "/* Begin PBXSourcesBuildPhase section */\n"
        f"\t\t{app_sources_phase} /* Sources */ = {{\n"
        "\t\t\tisa = PBXSourcesBuildPhase;\n"
        "\t\t\tbuildActionMask = 2147483647;\n"
        "\t\t\tfiles = (\n"
        + (phase_files("Sources", app_ref_ids) + "\n" if phase_files("Sources", app_ref_ids) else "")
        + "\t\t\t);\n"
        "\t\t\trunOnlyForDeploymentPostprocessing = 0;\n"
        "\t\t};\n"
        f"\t\t{test_sources_phase} /* Sources */ = {{\n"
        "\t\t\tisa = PBXSourcesBuildPhase;\n"
        "\t\t\tbuildActionMask = 2147483647;\n"
        "\t\t\tfiles = (\n"
        + (phase_files("Sources", test_ref_ids) + "\n" if phase_files("Sources", test_ref_ids) else "")
        + "\t\t\t);\n"
        "\t\t\trunOnlyForDeploymentPostprocessing = 0;\n"
        "\t\t};\n"
        "/* End PBXSourcesBuildPhase section */\n\n"
    )


def make_full_pbxproj() -> str:
    text = make_pbxproj()
    text += build_resource_phase_only()
    text += sources_phase_section()
    text += (
        "/* Begin PBXTargetDependency section */\n"
        f"\t\t{test_dependency_id} /* PBXTargetDependency */ = {{\n"
        "\t\t\tisa = PBXTargetDependency;\n"
        f"\t\t\ttarget = {app_target_id} /* DayFlow */;\n"
        f"\t\t\ttargetProxy = {test_proxy_id} /* PBXContainerItemProxy */;\n"
        "\t\t};\n"
        "/* End PBXTargetDependency section */\n\n"
        "/* Begin XCBuildConfiguration section */\n"
        + build_configurations()
        + "\n/* End XCBuildConfiguration section */\n\n"
        "/* Begin XCConfigurationList section */\n"
        + configuration_lists()
        + "/* End XCConfigurationList section */\n"
        "\t};\n"
        f"\trootObject = {project_id} /* Project object */;\n"
        "}\n"
    )
    return text


def make_scheme() -> str:
    app_ref = (
        f'<BuildableReference BuildableIdentifier="primary" '
        f'BlueprintIdentifier="{app_target_id}" BuildableName="DayFlow.app" '
        f'BlueprintName="DayFlow" ReferencedContainer="container:DayFlow.xcodeproj"/>'
    )
    test_ref = (
        f'<BuildableReference BuildableIdentifier="primary" '
        f'BlueprintIdentifier="{test_target_id}" BuildableName="DayFlowTests.xctest" '
        f'BlueprintName="DayFlowTests" ReferencedContainer="container:DayFlow.xcodeproj"/>'
    )
    return "\n".join(
        [
            '<?xml version="1.0" encoding="UTF-8"?>',
            '<Scheme LastUpgradeVersion="1540" version="1.7">',
            '   <BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES">',
            '      <BuildActionEntries>',
            '         <BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">',
            f"            {app_ref}",
            "         </BuildActionEntry>",
            "      </BuildActionEntries>",
            "   </BuildAction>",
            '   <TestAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv="YES">',
            "      <MacroExpansion>",
            f"         {app_ref}",
            "      </MacroExpansion>",
            "      <Testables>",
            '         <TestableReference skipped="NO" parallelizable="YES">',
            f"            {test_ref}",
            "         </TestableReference>",
            "      </Testables>",
            "   </TestAction>",
            '   <LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" debugServiceExtension="internal" allowLocationSimulation="YES">',
            "      <BuildableProductRunnable runnableDebuggingMode=\"0\">",
            f"         {app_ref}",
            "      </BuildableProductRunnable>",
            "   </LaunchAction>",
            '   <ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" savedToolIdentifier="" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES">',
            "      <BuildableProductRunnable runnableDebuggingMode=\"0\">",
            f"         {app_ref}",
            "      </BuildableProductRunnable>",
            "   </ProfileAction>",
            '   <AnalyzeAction buildConfiguration="Debug"/>',
            '   <ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>',
            "</Scheme>",
            "",
        ]
    )


def write_if_changed(path: Path, content: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    if not path.exists() or path.read_text(encoding="utf-8") != content:
        path.write_text(content, encoding="utf-8", newline="\n")


def main() -> None:
    project_dir = ROOT / f"{PROJECT_NAME}.xcodeproj"
    write_if_changed(project_dir / "project.pbxproj", make_full_pbxproj())
    write_if_changed(
        project_dir / "xcshareddata" / "xcschemes" / "DayFlow.xcscheme",
        make_scheme(),
    )
    write_if_changed(
        project_dir / "project.xcworkspace" / "contents.xcworkspacedata",
        "\n".join(
            [
                '<?xml version="1.0" encoding="UTF-8"?>',
                '<Workspace version = "1.0">',
                '   <FileRef location = "self:">',
                "   </FileRef>",
                "</Workspace>",
                "",
            ]
        ),
    )
    print(
        f"Generated {project_dir.relative_to(ROOT)}: "
        f"{len(app_swift)} app Swift files, {len(test_swift)} test Swift files."
    )
    if not entitlements.exists():
        print("WARNING: DayFlow/DayFlow.entitlements is missing.")
    if not asset_catalog.exists():
        print("WARNING: Assets.xcassets is missing.")


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Deterministic, dependency-free Xcode project generator. Run after adding files.

Environment switches:
  FINDERS_PUSH_ENTITLEMENTS=0  build without Finders/Finders.entitlements (aps-environment). The default
                               signs with it, which needs a paid Apple Developer team whose App ID has
                               the Push Notifications capability; a free Personal Team must set 0
                               (Documentation/DEPLOYMENT_KR.md).
"""
from pathlib import Path
import hashlib
import os

root = Path(__file__).resolve().parents[1]
project = root / 'Finders.xcodeproj'
project.mkdir(exist_ok=True)

# Same Firebase SDK family as Android (firebase-bom 35 / Messaging). Only Messaging and Installations
# are linked; the server identifies devices by Firebase installation ID (docs/push-notifications.md).
FIREBASE_URL = 'https://github.com/firebase/firebase-ios-sdk.git'
FIREBASE_MIN_VERSION = '13.0.0'
FIREBASE_PRODUCTS = ['FirebaseMessaging', 'FirebaseInstallations']
MARKETING_VERSION = '1.0.2'   # App Store 업데이트 1.0.2. Android versionName은 1.1.1
BUILD_NUMBER = '13'           # TestFlight 1.0.2 (13): 알림 탭 충돌 수정, 빈 게시판 안내 문구, 당겨서 새로고침 수정. Android versionCode는 8(1.1.1)

def uid(value):
    return hashlib.sha1(value.encode()).hexdigest()[:24].upper()

def quote(value):
    return '"' + str(value).replace('\\', '\\\\').replace('"', '\\"') + '"'

objects = []
def obj(key, body):
    objects.append(f'{uid(key)} = {{ {body} }};')

source_files = sorted((root / 'Finders').rglob('*.swift'))
resources_dir = root / 'Finders' / 'Resources'
resources = sorted(resources_dir.rglob('*.json')) + sorted(resources_dir.rglob('*.txt')) + sorted(resources_dir.rglob('*.otf')) + sorted(resources_dir.rglob('*.xcprivacy'))
# GoogleService-Info.plist (downloaded from the Firebase console) is bundled when present; the app
# configures Firebase only if it is in the bundle.
resources += sorted(resources_dir.glob('*.plist'))
resources = [p for p in resources if '.xcassets' not in str(p)]
resources += sorted(resources_dir.glob('*.xcassets'))
refs, sources, bundles = [], [], []
for path in source_files + resources:
    rel = path.relative_to(root).as_posix()
    if path.suffix == '.swift':
        kind = 'sourcecode.swift'
    elif path.suffix == '.xcassets':
        kind = 'folder.assetcatalog'
    elif path.suffix == '.otf':
        kind = 'file'
    elif path.suffix == '.plist':
        kind = 'text.plist.xml'
    else:
        kind = 'text'
    obj(rel, f'isa = PBXFileReference; lastKnownFileType = {kind}; path = {quote(rel)}; sourceTree = SOURCE_ROOT;')
    obj('build:' + rel, f'isa = PBXBuildFile; fileRef = {uid(rel)};')
    refs.append(uid(rel))
    (sources if path.suffix == '.swift' else bundles).append(uid('build:' + rel))

obj('package:firebase', f'isa = XCRemoteSwiftPackageReference; repositoryURL = {quote(FIREBASE_URL)}; requirement = {{ kind = upToNextMajorVersion; minimumVersion = {FIREBASE_MIN_VERSION}; }};')
frameworks = []
for product in FIREBASE_PRODUCTS:
    obj('product:' + product, f'isa = XCSwiftPackageProductDependency; package = {uid("package:firebase")}; productName = {product};')
    obj('build:product:' + product, f'isa = PBXBuildFile; productRef = {uid("product:" + product)};')
    frameworks.append(uid('build:product:' + product))

obj('product', 'isa = PBXFileReference; explicitFileType = wrapper.application; path = Finders.app; sourceTree = BUILT_PRODUCTS_DIR;')
obj('products', f'isa = PBXGroup; children = ({uid("product")}); name = Products; sourceTree = "<group>";')
obj('main', f'isa = PBXGroup; children = ({",".join(refs + [uid("products")])}); sourceTree = "<group>";')
obj('sources', f'isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = ({",".join(sources)}); runOnlyForDeploymentPostprocessing = 0;')
obj('resources', f'isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = ({",".join(bundles)}); runOnlyForDeploymentPostprocessing = 0;')
obj('frameworks', f'isa = PBXFrameworksBuildPhase; buildActionMask = 2147483647; files = ({",".join(frameworks)}); runOnlyForDeploymentPostprocessing = 0;')
entitlements = '' if os.environ.get('FINDERS_PUSH_ENTITLEMENTS') == '0' else 'CODE_SIGN_ENTITLEMENTS = Finders/Finders.entitlements; '
for config in ['Debug', 'Release']:
    common = 'CLANG_ENABLE_MODULES = YES; SDKROOT = iphoneos; IPHONEOS_DEPLOYMENT_TARGET = 17.0; SWIFT_VERSION = 5.0; SWIFT_STRICT_CONCURRENCY = targeted;'
    # ONLY_ACTIVE_ARCH keeps Debug on the simulator's own architecture; Swift packages are built that way too.
    debug = 'SWIFT_OPTIMIZATION_LEVEL = "-Onone"; SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG; DEBUG_INFORMATION_FORMAT = dwarf; ONLY_ACTIVE_ARCH = YES;' if config == 'Debug' else 'SWIFT_OPTIMIZATION_LEVEL = "-O"; DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";'
    obj('project:' + config, f'isa = XCBuildConfiguration; name = {config}; buildSettings = {{{common} {debug}}};')
    # Debug keeps the localhost ATS exception for Backend/; Release ships a plist without it.
    plist = 'Finders/Info.plist' if config == 'Debug' else 'Finders/Info-Release.plist'
    obj('target:' + config, f'isa = XCBuildConfiguration; name = {config}; buildSettings = {{ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon; CODE_SIGN_STYLE = Automatic; {entitlements}CURRENT_PROJECT_VERSION = {BUILD_NUMBER}; MARKETING_VERSION = {MARKETING_VERSION}; GENERATE_INFOPLIST_FILE = NO; INFOPLIST_FILE = {plist}; PRODUCT_BUNDLE_IDENTIFIER = kr.ac.konkuk.finders.app; PRODUCT_NAME = "$(TARGET_NAME)"; TARGETED_DEVICE_FAMILY = "1,2"; SUPPORTED_PLATFORMS = "iphoneos iphonesimulator"; SUPPORTS_MACCATALYST = NO; SWIFT_EMIT_LOC_STRINGS = YES; }};')
for scope in ['project', 'target']:
    obj(scope + ':configs', f'isa = XCConfigurationList; buildConfigurations = ({uid(scope + ":Debug")},{uid(scope + ":Release")}); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release;')
product_dependencies = ','.join(uid('product:' + product) for product in FIREBASE_PRODUCTS)
obj('target', f'isa = PBXNativeTarget; buildConfigurationList = {uid("target:configs")}; buildPhases = ({uid("sources")},{uid("frameworks")},{uid("resources")}); buildRules = (); dependencies = (); name = Finders; packageProductDependencies = ({product_dependencies}); productName = Finders; productReference = {uid("product")}; productType = "com.apple.product-type.application";')
obj('project', f'isa = PBXProject; attributes = {{LastUpgradeCheck = 2700;}}; buildConfigurationList = {uid("project:configs")}; compatibilityVersion = "Xcode 14.0"; developmentRegion = ko; knownRegions = (ko,en,Base); mainGroup = {uid("main")}; packageReferences = ({uid("package:firebase")}); productRefGroup = {uid("products")}; projectDirPath = ""; projectRoot = ""; targets = ({uid("target")});')
(project / 'project.pbxproj').write_text('// !$*UTF8*$!\n{ archiveVersion = 1; classes = {}; objectVersion = 56; objects = {\n' + '\n'.join(objects) + f'\n}}; rootObject = {uid("project")}; }}\n')
scheme_dir = project / 'xcshareddata' / 'xcschemes'
scheme_dir.mkdir(parents=True, exist_ok=True)
ref = f'<BuildableReference BuildableIdentifier="primary" BlueprintIdentifier="{uid("target")}" BuildableName="Finders.app" BlueprintName="Finders" ReferencedContainer="container:Finders.xcodeproj"/>'
(scheme_dir / 'Finders.xcscheme').write_text(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion="2700" version="1.3">
<BuildAction parallelizeBuildables="YES" buildImplicitDependencies="YES"><BuildActionEntries><BuildActionEntry buildForTesting="YES" buildForRunning="YES" buildForProfiling="YES" buildForArchiving="YES" buildForAnalyzing="YES">{ref}</BuildActionEntry></BuildActionEntries></BuildAction>
<TestAction buildConfiguration="Debug" shouldUseLaunchSchemeArgsEnv="YES"/>
<LaunchAction buildConfiguration="Debug" selectedDebuggerIdentifier="Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier="Xcode.IDEFoundation.Launcher.LLDB" launchStyle="0" useCustomWorkingDirectory="NO" ignoresPersistentStateOnLaunch="NO" debugDocumentVersioning="YES" allowLocationSimulation="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable></LaunchAction>
<ProfileAction buildConfiguration="Release" shouldUseLaunchSchemeArgsEnv="YES" useCustomWorkingDirectory="NO" debugDocumentVersioning="YES"><BuildableProductRunnable runnableDebuggingMode="0">{ref}</BuildableProductRunnable></ProfileAction>
<AnalyzeAction buildConfiguration="Debug"/><ArchiveAction buildConfiguration="Release" revealArchiveInOrganizer="YES"/>
</Scheme>''')
print(f'Generated {project}: {len(source_files)} Swift files, {len(resources)} resources, Firebase {FIREBASE_MIN_VERSION}+ ({", ".join(FIREBASE_PRODUCTS)}), entitlements {"on" if entitlements else "off"}')

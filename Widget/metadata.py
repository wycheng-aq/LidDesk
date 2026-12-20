"""Emit the macOS 26 metadata for our one Boolean SetValueIntent.

The Swift Command Line Tools have no appintentsmetadataprocessor. Keep the
intent declaration and this small schema in lockstep. Validate the compiled
type before packaging so that renaming it cannot ship an inert control.
"""
import json
from pathlib import Path
import re
import subprocess
import sys


def build(extension):
    executable = extension / "Contents/MacOS/LidControl"
    symbols = subprocess.check_output(["/usr/bin/nm", str(executable)], text=True)
    matches = re.findall(r"_\$s(10LidControl\w*?V)Mn$", symbols, flags=re.M)
    intent = "ChangeLidDesk"
    mangled = "10LidControl06ChangeA4DeskV"
    if mangled not in matches:
        raise SystemExit("ChangeLidDesk intent symbol changed, check Widget/metadata.py")
    output = extension / "Contents/Resources/Metadata.appintents"
    output.mkdir(parents=True, exist_ok=True)
    boolean = {"primitive": {"wrapper": {"typeIdentifier": 1}}}
    protocol = "com.apple.link.systemProtocol.SetValue"
    metadata = [protocol, {"empty": {}}]
    parameter = {
        "name": "value", "isOptional": False, "isInput": False,
        "title": {"alternatives": [], "key": "Enabled"},
        "valueType": boolean, "capabilities": 0, "dynamicOptionsSupport": 0,
        "inputConnectionBehavior": 0, "typeSpecificMetadata": [],
        "resolvableInputTypes": [{"kindValue": 0, "valueType": boolean}],
    }
    action = {
        "identifier": intent, "fullyQualifiedTypeName": f"LidControl.{intent}",
        "title": {"alternatives": [], "key": "LidDesk"}, "parameters": [parameter],
        "assistantDefinedSchemas": [], "assistantDefinedSchemaTraits": [],
        "authenticationPolicy": 0, "isAuthPolExplicit": False,
        "availabilityAnnotations": {"LNPlatformNameWildcard": {"introducedVersion": "*"}},
        "effectiveBundleIdentifiers": [], "isDiscoverable": False,
        "mangledTypeName": mangled, "mangledTypeNameV2": mangled,
        "mangledTypeNameByBundleIdentifier": {}, "mangledTypeNameByBundleIdentifierV2": {},
        "openAppWhenRun": False, "outputFlags": 0, "presentationStyle": 0,
        "requiredCapabilities": [], "supportedModes": 1,
        "systemProtocolMetadata": metadata, "systemProtocolMetadataV2": metadata,
        "systemProtocols": [protocol], "typeSpecificMetadata": [],
        "visibilityMetadata": {"assistantOnly": False, "isDiscoverable": False},
    }
    data = {
        "actions": {intent: action}, "assistantEntities": [], "assistantIntentNegativePhrases": [],
        "assistantIntents": [], "autoShortcuts": [], "entities": {}, "enums": [],
        "generator": {"name": "LidDesk", "version": "1.0"}, "negativePhrases": [], "queries": {},
        "shortcutTileColor": 14, "version": 1,
    }
    (output / "extract.actionsdata").write_text(json.dumps(data, sort_keys=True, indent=2))
    (output / "version.json").write_text(json.dumps({"version": "3.0", "toolsVersion": "1.0"}))


if __name__ == "__main__":
    build(Path(sys.argv[1]))

"""Generate and sign the Rumbra Ir shortcut on the development Mac.

Rumbra Ir receives one line per app and opens them in order, waiting between them, so the last line,
the app you drive with, ends up in front. Rumbra sends the companions first: `radarbot://` as a
camera alerter, then a Waze link that starts guidance behind. Radarbot takes no destination by link
on iOS, so for it the line is a one-line GPX, which the shortcut names Rumbra.gpx and opens in
Radarbot.
"""
import argparse
import plistlib
import subprocess
import tempfile
import uuid
from pathlib import Path

RADARBOT = "com.iteration-mobile.radarbot-free-ww"
CONDITIONAL = "is.workflow.actions.conditional"
REPEAT = "is.workflow.actions.repeat.each"
CONTAINS, GREATER = 99, 2


def action(identifier, **parameters):
    return {"WFWorkflowActionIdentifier": identifier,
            "WFWorkflowActionParameters": {"UUID": str(uuid.uuid4()).upper(), **parameters}}


def output(step, name):
    return {"WFSerializationType": "WFTextTokenAttachment",
            "Value": {"Type": "ActionOutput", "OutputName": name,
                      "OutputUUID": step["WFWorkflowActionParameters"]["UUID"]}}


def named(name):
    return {"WFSerializationType": "WFTextTokenAttachment", "Value": {"Type": "Variable", "VariableName": name}}


def condition(attachment):
    return {"Type": "Variable", "Variable": attachment}


SHORTCUT_INPUT = {"WFSerializationType": "WFTextTokenString",
                  "Value": {"string": "￼", "attachmentsByRange": {"{0, 1}": {"Type": "ExtensionInput"}}}}
ITEM = named("Repeat Item")


def block(identifier, start, body, otherwise=None):
    """An If or Repeat with its body, an optional Otherwise branch and its End."""
    group = str(uuid.uuid4()).upper()
    middle = [action(identifier, GroupingIdentifier=group, WFControlFlowMode=1), *otherwise] if otherwise else []
    return [action(identifier, GroupingIdentifier=group, WFControlFlowMode=0, **start), *body, *middle,
            action(identifier, GroupingIdentifier=group, WFControlFlowMode=2)]


def drive(gap):
    source = action("is.workflow.actions.gettext", WFTextActionText=SHORTCUT_INPUT)
    split = action("is.workflow.actions.text.split", WFTextSeparator="New Lines", text=output(source, "Text"))
    rename = action("is.workflow.actions.setitemname", WFInput=ITEM, WFName="Rumbra.gpx",
                    WFDontIncludeFileExtension=True)
    wait = block(CONDITIONAL, {"WFInput": condition(named("Repeat Index")), "WFCondition": GREATER,
                               "WFNumberValue": 1},
                 [action("is.workflow.actions.delay", WFDelayTime=gap)])
    opening = block(CONDITIONAL, {"WFInput": condition(ITEM), "WFCondition": CONTAINS,
                                  "WFConditionalActionString": "<gpx"},
                    [rename, action("is.workflow.actions.openin", WFInput=output(rename, "Renamed Item"),
                                    WFOpenInAskWhenRun=False, WFOpenInAppIdentifier=RADARBOT,
                                    WFSelectedApp={"BundleIdentifier": RADARBOT, "Name": "Radarbot"})],
                    [action("is.workflow.actions.openurl", WFInput=ITEM)])
    return [source, split,
            *block(REPEAT, {"WFInput": output(split, "Split Text")}, [*wait, *opening]),
            # Ending without output keeps Shortcuts from asking to return the last link.
            action("is.workflow.actions.nothing")]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gap", type=float, default=3.5,
                        help="Seconds each app gets to start before the next line opens")
    parser.add_argument("--output", type=Path, default=Path(".artifacts/Shortcuts"))
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    payload = {"WFWorkflowClientVersion": "3036.0.4", "WFWorkflowMinimumClientVersion": 900,
               "WFWorkflowMinimumClientVersionString": "900",
               "WFWorkflowIcon": {"WFWorkflowIconStartColor": 463140863, "WFWorkflowIconGlyphNumber": 59511},
               "WFWorkflowHasShortcutInputVariables": True,
               "WFWorkflowInputContentItemClasses": ["WFStringContentItem"],
               "WFWorkflowTypes": [], "WFWorkflowImportQuestions": [], "WFWorkflowActions": drive(args.gap)}
    with tempfile.TemporaryDirectory() as tmp:
        unsigned = Path(tmp) / "Rumbra Ir.shortcut"
        unsigned.write_bytes(plistlib.dumps(payload, fmt=plistlib.FMT_BINARY))
        signed = args.output / unsigned.name
        subprocess.run(["shortcuts", "sign", "--mode", "anyone", "--input", unsigned, "--output", signed],
                       check=True)
    print("Rumbra Ir", len(payload["WFWorkflowActions"]), "actions")


if __name__ == "__main__":
    main()

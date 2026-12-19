"""Generate and sign the Rumbra Ir shortcut on the development Mac.

Rumbra Ir receives two lines. It opens Radarbot as a camera alerter, then opens the first link
(usually Waze, which starts guidance behind) and finally the second line, the app you drive with.
Radarbot takes no destination by link on iOS, so for it the second line is a one-line GPX, which
the shortcut names Rumbra.gpx and opens in Radarbot.
"""
import argparse
import plistlib
import subprocess
import tempfile
import uuid
from pathlib import Path

RADARBOT = "com.iteration-mobile.radarbot-free-ww"
DELAY = "is.workflow.actions.delay"


def action(identifier, **parameters):
    return {"WFWorkflowActionIdentifier": identifier,
            "WFWorkflowActionParameters": {"UUID": str(uuid.uuid4()).upper(), **parameters}}


def output(step, name):
    return {"WFSerializationType": "WFTextTokenAttachment",
            "Value": {"Type": "ActionOutput", "OutputName": name,
                      "OutputUUID": step["WFWorkflowActionParameters"]["UUID"]}}


SHORTCUT_INPUT = {"WFSerializationType": "WFTextTokenString",
                  "Value": {"string": "￼", "attachmentsByRange": {"{0, 1}": {"Type": "ExtensionInput"}}}}


def variable(step, name):
    return {"Type": "Variable", "Variable": output(step, name)}


def drive(gap):
    source = action("is.workflow.actions.gettext", WFTextActionText=SHORTCUT_INPUT)
    split = action("is.workflow.actions.text.split", WFTextSeparator="New Lines",
                   text=output(source, "Text"))
    first = action("is.workflow.actions.getitemfromlist", WFItemSpecifier="First Item",
                   WFInput=output(split, "Split Text"))
    last = action("is.workflow.actions.getitemfromlist", WFItemSpecifier="Last Item",
                  WFInput=output(split, "Split Text"))
    return [action("is.workflow.actions.openapp", WFAppIdentifier=RADARBOT,
                   WFSelectedApp={"BundleIdentifier": RADARBOT, "Name": "Radarbot"}),
            action(DELAY, WFDelayTime=3), source, split,
            first, action("is.workflow.actions.openurl", WFInput=output(first, "Item from List")),
            action(DELAY, WFDelayTime=gap),
            last, *open_last(last),
            # Ending without output keeps Shortcuts from asking to return the last link.
            action("is.workflow.actions.nothing")]


def open_last(last):
    group = str(uuid.uuid4()).upper()
    named = action("is.workflow.actions.setitemname", WFInput=output(last, "Item from List"),
                   WFName="Rumbra.gpx", WFDontIncludeFileExtension=True)
    return [action("is.workflow.actions.conditional", GroupingIdentifier=group, WFControlFlowMode=0,
                   WFCondition=99, WFConditionalActionString="<gpx", WFInput=variable(last, "Item from List")),
            named,
            action("is.workflow.actions.openin", WFInput=output(named, "Renamed Item"), WFOpenInAskWhenRun=False,
                   WFOpenInAppIdentifier=RADARBOT,
                   WFSelectedApp={"BundleIdentifier": RADARBOT, "Name": "Radarbot"}),
            action("is.workflow.actions.conditional", GroupingIdentifier=group, WFControlFlowMode=1),
            action("is.workflow.actions.openurl", WFInput=output(last, "Item from List")),
            action("is.workflow.actions.conditional", GroupingIdentifier=group, WFControlFlowMode=2)]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gap", type=float, default=4,
                        help="Seconds Waze gets to start guidance before the next app opens")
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

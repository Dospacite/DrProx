#!/usr/bin/env python3
import json
import re
import subprocess
import sys
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
source = root / "native/src/proxmark3/doc/commands.json"
target = root / "app/lib/domain/generated_tools.dart"

root_groups = [
    ("hf", "High frequency", "NFC and high-frequency protocols."),
    ("lf", "Low frequency", "125 kHz and 134 kHz protocols."),
    ("smartcards", "Smart cards", "Contact cards, PIV, and EMV."),
    ("signals", "Signals and traces", "Captured signals and radio traffic."),
    ("device", "Device", "Proxmark3 hardware and antennas."),
    ("analysis", "Offline analysis", "Inspect data without touching a tag."),
    ("utilities", "Utilities", "General supported workflows."),
]

groups = {
    key: (None, title, summary)
    for key, title, summary in root_groups
}

group_titles = {
    "14a": "ISO 14443-A",
    "14b": "ISO 14443-B",
    "15": "ISO 15693",
    "mf": "MIFARE Classic",
    "mfu": "MIFARE Ultralight",
    "mfp": "MIFARE Plus",
    "mfdes": "MIFARE DESFire",
    "iclass": "iCLASS",
    "felica": "FeliCa",
    "legic": "LEGIC",
    "nfc": "NFC",
    "emv": "EMV",
    "piv": "PIV",
    "emrtd": "Electronic passports",
    "t55xx": "T55xx",
    "hitag": "Hitag",
    "410x": "EM410x",
    "4x05": "EM4x05",
    "4x50": "EM4x50",
    "4x70": "EM4x70",
}

mifare_namespaces = {"mf", "mfu", "mfp", "mfdes"}
hf_general_commands = {"search", "list", "plot", "sniff", "tune"}
lf_general_commands = {
    "search", "config", "cmdread", "read", "sim", "sniff", "tune",
    "biphaserawdecode", "fskrawdemod", "manrawdecode", "nrzrawdecode",
    "psk1rawdemod", "psk2rawdemod",
}


def group_title(token):
    return group_titles.get(token, token.replace("_", " ").replace("-", " ").title())


def add_group(group_id, parent_id, title, summary):
    existing = groups.get(group_id)
    value = (parent_id, title, summary)
    if existing is not None and existing != value:
        raise ValueError(f"conflicting tool group {group_id}")
    groups[group_id] = value


def group_for(command):
    tokens = command.split()
    domain = tokens[0]
    if domain == "hf":
        namespace = tokens[1] if len(tokens) > 1 else "general"
        if namespace in hf_general_commands:
            namespace = "general"
        if namespace in mifare_namespaces:
            add_group("hf-mifare", "hf", "MIFARE", "MIFARE card families.")
            group_id = f"hf-{namespace}"
            add_group(group_id, "hf-mifare", group_title(namespace), f"{group_title(namespace)} tools.")
            return group_id
        group_id = f"hf-{namespace}"
        add_group(group_id, "hf", group_title(namespace), f"{group_title(namespace)} tools.")
        return group_id
    if domain == "nfc":
        add_group("hf-nfc", "hf", "NFC", "General NFC workflows.")
        return "hf-nfc"
    if domain == "lf":
        namespace = tokens[1] if len(tokens) > 1 else "general"
        if namespace in lf_general_commands:
            namespace = "general"
        if namespace == "em" and len(tokens) > 2:
            family = tokens[2]
            add_group("lf-em", "lf", "EM", "EM tag families.")
            group_id = f"lf-em-{family}"
            add_group(group_id, "lf-em", group_title(family), f"{group_title(family)} tools.")
            return group_id
        group_id = f"lf-{namespace}"
        add_group(group_id, "lf", group_title(namespace), f"{group_title(namespace)} tools.")
        return group_id
    if domain in {"smart", "piv", "emv"}:
        group_id = f"smartcards-{domain}"
        add_group(group_id, "smartcards", group_title(domain), f"{group_title(domain)} tools.")
        return group_id
    if domain in {"trace", "data"}:
        group_id = f"signals-{domain}"
        title = "Traces" if domain == "trace" else "Signal data"
        add_group(group_id, "signals", title, f"{title} tools.")
        return group_id
    if domain == "hw":
        return "device"
    if domain in {"analyse", "reveng"}:
        return "analysis"
    return "utilities"

blocked_prefixes = (
    "script ", "mqtt ", "prefs ", "mem ", "usart ", "hw dbg",
    "hw bootloader", "hw readmem", "hw set", "analyse a", "analyse foo",
    "analyse crc", "analyse demodbuff",
)
blocked_words = re.compile(
    r"\b(debug(?:ging)?|tests? the implementation|internal functionality|test command|experiment|garbage|stub method)\b",
    re.I,
)
stub_commands = {
    "analyse dates",
    "hf fudan rdbl",
    "hf fudan wrbl",
    "hf mfp ndefformat",
    "hf mfp ndefwrite",
    "hf ntag424 view",
    "lf destron sim",
    "lf motorola sim",
    "lf simbidir",
}


def include(command, item):
    if command in stub_commands:
        return False
    if "debug" in command or "selftest" in command or re.search(r"(?:^| )test(?:_|$)", command):
        return False
    if command.endswith(" help") or " help " in command:
        return False
    if command.startswith(blocked_prefixes):
        return False
    if command in {"clear", "exit", "quit", "msleep", "rem"}:
        return False
    return not blocked_words.search(item.get("description", ""))


def parser(command):
    if command.startswith("hw "):
        return "details"
    if any(word in command.split() for word in ("autopwn", "chk", "dump")):
        return "recovery"
    if command.startswith("trace ") or command.endswith((" list", " sniff")):
        return "trace"
    if command == "auto" or command.endswith((" info", " reader", " search")):
        return "identity"
    return "structured"


def risk(command, description):
    text = f"{command} {description}".lower()
    if any(word in text for word in ("wipe", "erase", "cannot be undone", "destroy")):
        return "destructive"
    if any(word in command.split() for word in ("write", "wrbl", "restore", "clone", "setuid", "protect")):
        return "writesTag"
    if any(word in command.split() for word in ("autopwn", "brute", "sniff", "watch", "tune")):
        return "longRunning"
    return "readOnly"


def dart(value):
    return json.dumps(value, ensure_ascii=True).replace("$", r"\$")


def human_name(command):
    prefixes = {
        "hf 14a ": "ISO 14443-A ",
        "hf 14b ": "ISO 14443-B ",
        "hf 15 ": "ISO 15693 ",
        "hf mf ": "MIFARE Classic ",
        "hf mfu ": "MIFARE Ultralight ",
        "hf mfp ": "MIFARE Plus ",
        "hf mfdes ": "MIFARE DESFire ",
        "lf em 410x ": "EM410x ",
        "lf hid ": "HID Prox ",
        "lf t55xx ": "T55xx ",
    }
    acronyms = {
        "hf": "HF", "lf": "LF", "emv": "EMV", "nfc": "NFC",
        "ndef": "NDEF", "uid": "UID", "piv": "PIV", "crc": "CRC",
        "usb": "USB", "asn1": "ASN.1", "iclass": "iCLASS",
    }
    def title(words):
        return " ".join(acronyms.get(word.lower(), word.capitalize()) for word in words.split())
    for prefix, replacement in prefixes.items():
        if command.startswith(prefix):
            return replacement + title(command[len(prefix):])
    return title(command)


def arguments(item, suffix):
    result = []
    seen = set()
    required_usage = re.sub(r"\[[^]]*\]", " ", suffix)
    for raw in item.get("options", []):
        option = raw.strip()
        positional = re.match(r"^<([^>]+)>\s*(.*)$", option)
        if positional:
            value_type, description = positional.groups()
            key = re.sub(r"[^a-z0-9]+", "-", value_type.lower()).strip("-") or "value"
            if key in seen:
                continue
            seen.add(key)
            hint_parts = [f"<{value_type}>", description.strip()]
            accepts = bool(re.search(r"file|dump|trace|dictionary|keys|filename|<fn>", " ".join(hint_parts), re.I))
            required = bool(re.search(rf"(?<!\[){re.escape(f'<{value_type}>')}", required_usage))
            result.append(
                "ToolArg("
                f"key: {dart(key)}, label: {dart(key.replace('-', ' ').capitalize())}, "
                f"hint: {dart(' · '.join(part for part in hint_parts if part))}, "
                f"required: {'true' if required else 'false'}, "
                f"acceptsArtifacts: {'true' if accepts else 'false'}, toggle: false)"
            )
            continue
        aliases = []
        remainder = option
        while remainder.startswith("-"):
            alias_match = re.match(r"^(--?[^\s,]+)(?:,\s*|\s+|$)(.*)$", remainder)
            if not alias_match:
                break
            aliases.append(alias_match.group(1))
            remainder = alias_match.group(2)
        if not aliases:
            continue
        value_match = re.match(r"^<([^>]+)>\s*(.*)$", remainder)
        if value_match:
            value_type, description = value_match.groups()
        else:
            value_type, description = None, remainder
        flag = next((alias for alias in aliases if alias.startswith("--")), aliases[0])
        if "help" in flag or description.strip().lower() == "this help":
            continue
        key = re.sub(r"[^a-z0-9]+", "-", flag.lower()).strip("-")
        if not key or key in seen:
            continue
        seen.add(key)
        if value_type is None:
            for alias in aliases:
                usage_value = re.search(
                    rf"(?<!\S){re.escape(alias)}\s+(?:<([^>]+)>|([a-zA-Z][\w-]*))",
                    suffix,
                )
                if usage_value:
                    value_type = usage_value.group(1) or usage_value.group(2)
                    break
        label = key.replace("-", " ").capitalize()
        hint_parts = [part for part in (f"<{value_type}>" if value_type else "", description.strip()) if part]
        accepts = bool(re.search(r"file|dump|trace|dictionary|keys|filename|<fn>", " ".join(hint_parts), re.I))
        required = any(
            re.search(rf"(?<!\S){re.escape(alias)}(?!\S)", required_usage)
            for alias in aliases
        )
        result.append(
            "ToolArg("
            f"key: {dart(key)}, label: {dart(label)}, flag: {dart(flag)}, "
            f"hint: {dart(' · '.join(hint_parts))}, "
            f"required: {'true' if required else 'false'}, "
            f"acceptsArtifacts: {'true' if accepts else 'false'}, "
            f"toggle: {'true' if value_type is None else 'false'})"
        )
    for positional in re.finditer(r"<([^>]+)>", suffix):
        prefix = suffix[:positional.start()].rstrip()
        previous = re.search(r"(\S+)$", prefix)
        previous_raw = previous.group(1) if previous else ""
        previous_token = "" if previous_raw.endswith("]") else previous_raw.lstrip("[({")
        if previous_token.startswith("-"):
            continue
        value_type = positional.group(1)
        key = re.sub(r"[^a-z0-9]+", "-", value_type.lower()).strip("-") or "value"
        if key in seen:
            continue
        seen.add(key)
        required = f"<{value_type}>" in required_usage
        accepts = bool(re.search(r"file|dump|trace|dictionary|keys|filename|\bfn\b", value_type, re.I))
        result.append(
            "ToolArg("
            f"key: {dart(key)}, label: {dart(key.replace('-', ' ').capitalize())}, "
            f"hint: {dart(f'<{value_type}>')}, required: {'true' if required else 'false'}, "
            f"acceptsArtifacts: {'true' if accepts else 'false'}, toggle: false)"
        )
    if not result and suffix:
        required = bool(required_usage.strip())
        result.append(
            "ToolArg(key: \"options\", label: \"Options\", "
            f"hint: {dart(suffix)}, required: {'true' if required else 'false'}, acceptsArtifacts: "
            f"{'true' if re.search(r'file|dump|trace|dictionary|keys', suffix, re.I) else 'false'})"
        )
    return result


data = json.loads(source.read_text())["commands"]
data["auto"] = {
    "command": "auto",
    "description": "Identify an unknown LF or HF tag",
    "offline": False,
    "options": ["-h, --help This help"],
    "usage": "auto [-h]",
}
tools = []
for command, item in sorted(data.items()):
    if not include(command, item):
        continue
    usage = item.get("usage", "").strip()
    suffix = usage[len(command):].strip() if usage.startswith(command) else ""
    suffix = re.sub(r"(?:\s*\[-h\]|\s*-h\b)", "", suffix).strip()
    description = re.sub(r"\s+", " ", item.get("description", "")).strip().rstrip(".")
    tool_id = re.sub(r"[^a-z0-9]+", "-", command.lower()).strip("-")
    args = arguments(item, suffix)
    tools.append(
        "  Pm3Tool("
        f"id: {dart(tool_id)}, groupId: {dart(group_for(command))}, "
        f"name: {dart(human_name(command))}, blurb: {dart(description or command)}, "
        f"command: {dart(command)}, usage: {dart(usage)}, "
        f"parser: ToolParserKind.{parser(command)}, "
        f"offline: {'true' if item.get('offline') else 'false'}, "
        f"risk: ToolRisk.{risk(command, description)}, "
        f"args: [{', '.join(args)}]),"
    )

lines = [
    "// GENERATED by tools/gen_tool_catalog.py from the bundled Proxmark3 command catalog.",
    "// Edit the generator or upstream catalog, never this file.",
    "",
    "import 'tools.dart';",
    "",
    "const generatedToolCategories = <ToolCategory>[",
]
ordered_groups = []


def append_group(group_id):
    ordered_groups.append(group_id)
    children = [
        child_id for child_id, value in groups.items()
        if value[0] == group_id
    ]
    for child_id in sorted(children, key=lambda item: groups[item][1].lower()):
        append_group(child_id)


for key, _, _ in root_groups:
    append_group(key)

for key in ordered_groups:
    parent, title, summary = groups[key]
    parent_arg = "" if parent is None else f", parentId: {dart(parent)}"
    lines.append(
        f"  ToolCategory(id: {dart(key)}, title: {dart(title)}, summary: {dart(summary)}{parent_arg}),"
    )
lines.extend(["] ;".replace(" ", ""), "", "const generatedTools = <Pm3Tool>["])
lines.extend(tools)
lines.extend(["];", ""])
rendered = "\n".join(lines)
with tempfile.NamedTemporaryFile(mode="w", suffix=".dart", delete=False) as temp:
    temp.write(rendered)
    temp_path = Path(temp.name)
try:
    subprocess.run(["dart", "format", str(temp_path)], check=True, capture_output=True)
    rendered = temp_path.read_text()
finally:
    temp_path.unlink(missing_ok=True)
if "--check" in sys.argv:
    if not target.exists() or target.read_text() != rendered:
        raise SystemExit("generated tool catalog is stale")
else:
    target.write_text(rendered)
print(f"generated {len(tools)} tools")

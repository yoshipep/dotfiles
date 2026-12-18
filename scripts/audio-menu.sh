#!/usr/bin/env bash
# Audio device picker for Sway: choose the default output or input with fuzzel.
# Bound to a right click on the waybar volume icon. Devices come from pw-dump
# (pactl isn't installed); wpctl set-default makes the choice default, and
# wireplumber moves the streams that weren't pinned to a device by hand.
set -u

for dep in fuzzel pw-dump wpctl jq notify-send; do
	command -v "$dep" >/dev/null || {
		notify-send -u critical 'Audio' "audio-menu.sh: $dep is not installed"
		exit 1
	}
done

# One TSV row per device: id, kind, current (1/0), description. Sinks first.
# The defaults live in the "default" metadata object as {"name": node.name}.
rows=$(pw-dump | jq -r '
	(map(select(.type == "PipeWire:Interface:Metadata"
	            and .props["metadata.name"] == "default"))[0].metadata // []) as $md
	| ($md | map(select(.key == "default.audio.sink"))[0].value.name // "") as $sink
	| ($md | map(select(.key == "default.audio.source"))[0].value.name // "") as $src
	| map(select(.type == "PipeWire:Interface:Node") | .info.props
	      | select(."media.class" == "Audio/Sink" or ."media.class" == "Audio/Source"))
	| (map(select(."media.class" == "Audio/Sink")) + map(select(."media.class" == "Audio/Source")))[]
	| [."object.id",
	   (if ."media.class" == "Audio/Sink" then "out" else "in" end),
	   (if ."node.name" == $sink or ."node.name" == $src then 1 else 0 end),
	   (."node.description" // ."node.nick" // ."node.name")]
	| @tsv')

[ -z "$rows" ] && { notify-send 'Audio' 'No audio devices found'; exit 0; }

# 󰕾 output, 󰍬 input; ● marks the current default of each kind.
idx=$(printf '%s\n' "$rows" |
	awk -F'\t' '{ printf "%s %s %s\n", ($3 ? "●" : " "), ($2 == "out" ? "󰕾" : "󰍬"), $4 }' |
	fuzzel --dmenu --index --prompt 'Audio: ') || exit 0
[ -z "$idx" ] || [ "$idx" -lt 0 ] && exit 0

IFS=$'\t' read -r id _ _ desc < <(printf '%s\n' "$rows" | sed -n "$((idx + 1))p")
[ -n "${id:-}" ] || exit 0

if ! err=$(wpctl set-default "$id" 2>&1); then
	notify-send -u critical 'Audio' "Could not switch to $desc: ${err:-unknown error}"
	exit 1
fi

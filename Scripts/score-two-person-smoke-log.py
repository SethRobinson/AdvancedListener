#!/usr/bin/env python3
import argparse
import difflib
import json
import math
import os
import re
import sys
import unicodedata
import urllib.error
import urllib.request
from pathlib import Path


ENTRY_EVENTS = {"live.entry.created", "live.entry.updated", "live.entry.finalized"}
QUALITY_SUFFIX_RE = re.compile(r"-(clean|room|noisy)$")


def load_jsonl(path):
    events = []
    with path.open("r", encoding="utf-8") as handle:
        for line_number, line in enumerate(handle, start=1):
            stripped = line.strip()
            if not stripped:
                continue
            try:
                events.append(json.loads(stripped))
            except json.JSONDecodeError as exc:
                raise SystemExit(f"{path}:{line_number}: invalid JSON: {exc}") from exc
    return events


def as_float(value, default=None):
    if value is None:
        return default
    try:
        return float(value)
    except (TypeError, ValueError):
        return default


def as_int(value, default=0):
    try:
        return int(value)
    except (TypeError, ValueError):
        return default


def base_clip_name(name):
    return QUALITY_SUFFIX_RE.sub("", name or "")


def normalize_for_ratio(text):
    normalized = unicodedata.normalize("NFKC", text or "").lower()
    pieces = []
    last_was_space = False
    for char in normalized:
        if char.isalnum():
            pieces.append(char)
            last_was_space = False
        elif char.isspace():
            if not last_was_space:
                pieces.append(" ")
                last_was_space = True
        else:
            if not last_was_space:
                pieces.append(" ")
                last_was_space = True
    return " ".join("".join(pieces).split())


def word_tokens(text):
    return re.findall(r"[a-z0-9]+", normalize_for_ratio(text))


def similarity(expected, actual):
    expected_norm = normalize_for_ratio(expected)
    actual_norm = normalize_for_ratio(actual)
    if not expected_norm and not actual_norm:
        return 1.0
    if not expected_norm or not actual_norm:
        return 0.0
    return difflib.SequenceMatcher(None, expected_norm, actual_norm).ratio()


def edit_distance(expected, actual):
    previous = list(range(len(actual) + 1))
    for expected_index, expected_item in enumerate(expected, start=1):
        current = [expected_index]
        for actual_index, actual_item in enumerate(actual, start=1):
            current.append(
                min(
                    current[-1] + 1,
                    previous[actual_index] + 1,
                    previous[actual_index - 1] + (expected_item != actual_item),
                )
            )
        previous = current
    return previous[-1]


def source_accuracy(expected, actual, language):
    if language == "en":
        expected_units = word_tokens(expected)
        actual_units = word_tokens(actual)
    else:
        expected_units = [char for char in normalize_for_ratio(expected) if not char.isspace()]
        actual_units = [char for char in normalize_for_ratio(actual) if not char.isspace()]
    if not expected_units:
        return 1.0 if not actual_units else 0.0
    error_rate = edit_distance(expected_units, actual_units) / len(expected_units)
    return max(0.0, 1.0 - error_rate)


def other_language(language, source_language, target_language):
    if language == source_language:
        return target_language
    if language == target_language:
        return source_language
    return target_language if language != target_language else source_language


def expected_side(language, source_language, target_language):
    if language == source_language:
        return "sourceSpeaker"
    if language == target_language:
        return "targetSpeaker"
    return None


def load_reference(path):
    manifest = json.loads(path.read_text(encoding="utf-8"))
    by_clip = {}
    for turn in manifest.get("turns", []):
        by_clip[turn["resource_base"]] = turn
    return manifest, by_clip


def entry_candidates(events):
    candidates = []
    for event in events:
        if event.get("event") not in ENTRY_EVENTS:
            continue
        text = event.get("text") or ""
        if not text:
            continue
        timestamp = as_float(event.get("timestamp"))
        if timestamp is None:
            continue
        candidates.append(
            {
                "timestamp": timestamp,
                "event": event.get("event"),
                "id": event.get("id"),
                "side": event.get("side"),
                "lane": event.get("lane"),
                "language": event.get("language"),
                "text": text,
            }
        )
    return candidates


def latest_canonical_snapshot(events):
    pending = []
    latest = []
    for event in events:
        name = event.get("event")
        if name == "live.reconciliation.requested":
            pending = []
        elif name == "live.canonical.turn":
            pending.append(event)
        elif name == "live.reconciliation.completed":
            expected_count = as_int(event.get("canonical_turns"), len(pending))
            if expected_count == 0:
                latest = []
            elif len(pending) >= expected_count:
                latest = pending[-expected_count:]
            pending = []

    return sorted(
        latest,
        key=lambda event: (
            as_int(event.get("audio_start_ms"), 2**63 - 1),
            as_int(event.get("segment_index"), 0),
            as_float(event.get("timestamp"), math.inf),
        ),
    )


def match_canonical_turns(windows, canonical_turns, source_language, target_language):
    matches = []
    missing = []
    cursor = 0
    for window in windows:
        reference = window["reference"]
        language = reference["language"]
        side = expected_side(language, source_language, target_language)
        selected = None
        while cursor < len(canonical_turns):
            candidate = canonical_turns[cursor]
            cursor += 1
            if candidate.get("side") == side and candidate.get("source_language") == language:
                selected = candidate
                break

        checks = [
            ("source", language, reference["text"], "source_text"),
            (
                "translation",
                other_language(language, source_language, target_language),
                reference["expected_translation"],
                "translated_text",
            ),
        ]
        for lane, lane_language, expected, field in checks:
            actual = (selected or {}).get(field) or ""
            score = (
                source_accuracy(expected, actual, lane_language)
                if lane == "source"
                else similarity(expected, actual)
            )
            match = {
                "clip": window["clip"],
                "index": window["index"],
                "side": side,
                "lane": lane,
                "language": lane_language,
                "expected": expected,
                "actual": actual,
                "score": score,
                "score_percent": percent(score),
                "timestamp": as_float((selected or {}).get("timestamp")),
                "candidate_count": 1 if actual else 0,
                "combined_entry_count": 1 if actual else 0,
                "canonical_turn_id": (selected or {}).get("id"),
                "window_start": window["window_start"] - 1.0,
                "window_end": window["window_end"] + 4.0,
            }
            matches.append(match)
            if not actual:
                missing.append(match)
    return matches, missing


def played_turns(events, sequence, reference_by_clip):
    played = []
    for event in events:
        if event.get("event") != "speaker_test.audio.played":
            continue
        if sequence and event.get("sequence") != sequence:
            continue
        timestamp = as_float(event.get("timestamp"))
        if timestamp is None:
            continue
        clip = event.get("clip") or ""
        base = base_clip_name(clip)
        reference = reference_by_clip.get(base)
        if reference is None:
            raise SystemExit(f"No reference manifest entry for played clip {clip!r} ({base!r}).")
        played.append(
            {
                "timestamp": timestamp,
                "index": as_int(event.get("index"), len(played)),
                "clip": clip,
                "base": base,
                "language": event.get("language") or reference.get("language"),
                "reference": reference,
            }
        )
    played.sort(key=lambda item: (item["index"], item["timestamp"]))
    return played


def speaker_start_timestamp(events, sequence, fallback):
    starts = [
        as_float(event.get("timestamp"))
        for event in events
        if event.get("event") == "speaker_test.audio.started"
        and (not sequence or event.get("sequence") == sequence)
    ]
    starts = [timestamp for timestamp in starts if timestamp is not None]
    if starts:
        return min(starts)
    return fallback


def turn_windows(played, started_at):
    windows = []
    for index, turn in enumerate(played):
        previous_timestamp = played[index - 1]["timestamp"] if index > 0 else started_at
        next_timestamp = played[index + 1]["timestamp"] if index + 1 < len(played) else turn["timestamp"] + 12.0
        start = min(previous_timestamp, turn["timestamp"] - 12.0)
        if index == 0 and started_at is not None:
            start = min(started_at - 0.5, start)
        end = max(next_timestamp, turn["timestamp"] + 2.0)
        windows.append({**turn, "window_start": start, "window_end": end})
    return windows


def collapse_progressive_candidates(candidates):
    by_id = {}
    loose = []
    for candidate in candidates:
        candidate_id = candidate.get("id")
        if not candidate_id:
            loose.append(candidate)
            continue

        existing = by_id.get(candidate_id)
        if existing is None or candidate["timestamp"] >= existing["timestamp"]:
            by_id[candidate_id] = candidate

    collapsed = [*by_id.values(), *loose]
    collapsed.sort(key=lambda candidate: (candidate["timestamp"], candidate.get("id") or ""))
    return collapsed


def combined_candidate_options(candidates, max_entries=4):
    options = []
    for start_index in range(len(candidates)):
        parts = []
        ids = []
        events = []
        for candidate in candidates[start_index:start_index + max_entries]:
            text = (candidate["text"] or "").strip()
            if not text:
                continue
            parts.append(text)
            ids.append(candidate.get("id") or "")
            events.append(candidate.get("event") or "")
            options.append(
                {
                    "text": " ".join(parts),
                    "timestamp": candidates[start_index]["timestamp"],
                    "event": "combined" if len(parts) > 1 else events[-1],
                    "id": "+".join(item for item in ids if item),
                    "entry_count": len(parts),
                }
            )
    return options


def choose_best(candidates, side, lane, language, expected, start, end, scorer=similarity):
    scoped = [
        candidate
        for candidate in candidates
        if candidate["side"] == side
        and candidate["lane"] == lane
        and candidate["language"] == language
        and start <= candidate["timestamp"] <= end
    ]
    if not scoped:
        return {
            "score": 0.0,
            "text": "",
            "timestamp": None,
            "event": None,
            "id": None,
            "candidate_count": 0,
            "combined_entry_count": 0,
        }

    collapsed = collapse_progressive_candidates(scoped)
    options = combined_candidate_options(collapsed)
    if not options:
        return {
            "score": 0.0,
            "text": "",
            "timestamp": None,
            "event": None,
            "id": None,
            "candidate_count": len(collapsed),
            "combined_entry_count": 0,
        }

    def sort_key(option):
        ratio = scorer(expected, option["text"])
        text_length = len(normalize_for_ratio(option["text"]))
        return (ratio, option["entry_count"], text_length, option["timestamp"])

    best = max(options, key=sort_key)
    return {
        "score": scorer(expected, best["text"]),
        "text": best["text"],
        "timestamp": best["timestamp"],
        "event": best["event"],
        "id": best["id"],
        "candidate_count": len(collapsed),
        "combined_entry_count": best["entry_count"],
    }


def first_word_drop(expected, actual):
    expected_words = word_tokens(expected)
    actual_words = word_tokens(actual)
    if not expected_words:
        return None
    first = expected_words[0]
    if actual_words and actual_words[0] == first:
        return None

    expected_norm = normalize_for_ratio(expected)
    actual_norm = normalize_for_ratio(actual)
    without_first = " ".join(expected_words[1:])
    full_ratio = difflib.SequenceMatcher(None, expected_norm, actual_norm).ratio() if expected_norm else 0.0
    without_ratio = difflib.SequenceMatcher(None, without_first, actual_norm).ratio() if without_first else 0.0

    if not actual_words or (first not in actual_words and without_ratio >= full_ratio + 0.015):
        return {
            "expected_first_word": first,
            "actual_first_word": actual_words[0] if actual_words else "",
            "full_score": full_ratio,
            "without_first_score": without_ratio,
        }
    return None


def source_initial_drop(expected, actual, language):
    if language == "en":
        return first_word_drop(expected, actual)

    match = re.match(r"^\s*([^、，,。.!?！？\s]{1,8})[、，,。.!?！？\s]", expected or "")
    if not match:
        return None
    expected_initial = normalize_for_ratio(match.group(1)).replace(" ", "")
    actual_initial = normalize_for_ratio(actual)[: len(expected_initial)].replace(" ", "")
    if expected_initial and actual_initial == expected_initial:
        return None

    without_initial = (expected or "")[match.end():]
    full_score = source_accuracy(expected, actual, language)
    without_score = source_accuracy(without_initial, actual, language)
    if expected_initial and without_score >= full_score + 0.01:
        return {
            "expected_first_word": match.group(1),
            "actual_first_word": actual_initial,
            "full_score": full_score,
            "without_first_score": without_score,
        }
    return None


def stream_key(side, lane, language):
    return f"{side}/{lane}/{language}"


def stream_gap_report(candidates, windows, source_language, target_language, max_gap):
    expected_periods = {}
    for window in windows:
        language = window["reference"]["language"]
        side = expected_side(language, source_language, target_language)
        if side is None:
            continue
        translation_language = other_language(language, source_language, target_language)
        for lane, expected_language in (("source", language), ("translation", translation_language)):
            key = stream_key(side, lane, expected_language)
            period = expected_periods.setdefault(key, [math.inf, -math.inf])
            period[0] = min(period[0], window["window_start"])
            period[1] = max(period[1], window["timestamp"] + 10.0)

    reports = []
    for key, (start, end) in sorted(expected_periods.items()):
        side, lane, language = key.split("/", 2)
        timestamps = sorted(
            candidate["timestamp"]
            for candidate in candidates
            if candidate["side"] == side
            and candidate["lane"] == lane
            and candidate["language"] == language
            and start <= candidate["timestamp"] <= end
        )
        gaps = []
        if timestamps:
            gaps.append((timestamps[0] - start, start, timestamps[0]))
            gaps.extend((b - a, a, b) for a, b in zip(timestamps, timestamps[1:]))
            gaps.append((end - timestamps[-1], timestamps[-1], end))
            worst = max(gaps, key=lambda item: item[0])
        else:
            worst = (end - start, start, end)
        reports.append(
            {
                "stream": key,
                "event_count": len(timestamps),
                "active_start": start,
                "active_end": end,
                "max_gap": worst[0],
                "gap_start": worst[1],
                "gap_end": worst[2],
                "failed": worst[0] > max_gap or not timestamps,
            }
        )
    return reports


def audio_chunk_report(events, active_start, active_end, max_gap):
    chunks = []
    suppressed = 0
    for event in events:
        if event.get("event") != "live.audio.chunk":
            continue
        timestamp = as_float(event.get("timestamp"))
        if timestamp is None or not (active_start <= timestamp <= active_end):
            continue
        chunks.append(timestamp)
        if str(event.get("suppressed", "")).lower() == "true":
            suppressed += 1
    chunks.sort()
    if not chunks:
        return {
            "event_count": 0,
            "suppressed_count": suppressed,
            "max_gap": active_end - active_start,
            "gap_start": active_start,
            "gap_end": active_end,
            "failed": True,
        }
    gaps = [(chunks[0] - active_start, active_start, chunks[0])]
    gaps.extend((b - a, a, b) for a, b in zip(chunks, chunks[1:]))
    gaps.append((active_end - chunks[-1], chunks[-1], active_end))
    worst = max(gaps, key=lambda item: item[0])
    return {
        "event_count": len(chunks),
        "suppressed_count": suppressed,
        "max_gap": worst[0],
        "gap_start": worst[1],
        "gap_end": worst[2],
        "failed": worst[0] > max_gap or suppressed > 0,
    }


def percentile(values, quantile):
    if not values:
        return None
    ordered = sorted(values)
    index = max(0, min(len(ordered) - 1, math.ceil(len(ordered) * quantile) - 1))
    return ordered[index]


def latency_report(events, played, source_language, target_language):
    rows = []
    for position, turn in enumerate(played):
        language = turn["reference"]["language"]
        side = expected_side(language, source_language, target_language)
        target = other_language(language, source_language, target_language)
        search_start = played[position - 1]["timestamp"] + 0.25 if position > 0 else turn["timestamp"] - 15.0
        search_end = played[position + 1]["timestamp"] if position + 1 < len(played) else turn["timestamp"] + 15.0
        stable = [
            as_float(event.get("timestamp"))
            for event in events
            if event.get("event") == "live.canonical.turn"
            and event.get("side") == side
            and event.get("source_language") == language
            and event.get("target_language") == target
            and search_start <= (as_float(event.get("timestamp"), -math.inf)) <= search_end
        ]
        stable = [value for value in stable if value is not None]
        rows.append(
            {
                "index": turn["index"],
                "stable_seconds_after_source_end": max(0.0, min(stable) - turn["timestamp"])
                if stable else None,
            }
        )
    stable_values = [row["stable_seconds_after_source_end"] for row in rows if row["stable_seconds_after_source_end"] is not None]
    return {
        "stable_p95_seconds": percentile(stable_values, 0.95),
        "stable_count": len(stable_values),
        "turns": rows,
    }


def canonical_structure_report(canonical_turns, source_language, target_language):
    route_errors = []
    missing_translations = []
    translation_language_errors = []
    unresolved_bilingual_merges = []
    for event in canonical_turns:
        expected = expected_side(event.get("source_language"), source_language, target_language)
        if expected is not None and event.get("side") != expected:
            route_errors.append(event)
        if as_int(event.get("translation_text_length"), 0) <= 0:
            missing_translations.append(event)
        text = event.get("source_text") or ""
        translated_text = event.get("translated_text") or ""
        expected_translation_language = event.get("target_language")
        if expected_translation_language == "en" and re.search(r"[\u3040-\u30ff]", translated_text):
            translation_language_errors.append(event)
        if expected_translation_language == "ja" and translated_text and not re.search(r"[\u3040-\u30ff\u3400-\u9fff]", translated_text):
            translation_language_errors.append(event)
        has_latin_word = bool(re.search(r"[A-Za-z]{3,}", text))
        has_japanese = bool(re.search(r"[\u3040-\u30ff]", text))
        observation_count = len([item for item in (event.get("observation_ids") or "").split(",") if item])
        if observation_count > 1 and has_latin_word and has_japanese:
            unresolved_bilingual_merges.append(event)
    return {
        "turn_count": len(canonical_turns),
        "route_errors": route_errors,
        "missing_translations": missing_translations,
        "translation_language_errors": translation_language_errors,
        "unresolved_bilingual_merges": unresolved_bilingual_merges,
    }


def percent(value):
    return round(value * 100.0, 1)


def average(scores):
    return sum(scores) / len(scores) if scores else 0.0


def summarize_scores(matches, lane):
    scores = [match["score"] for match in matches if match["lane"] == lane]
    return {
        "count": len(scores),
        "average": average(scores),
        "minimum": min(scores) if scores else 0.0,
    }


def semantic_translation_judge(matches, model, api_key):
    translation_matches = [match for match in matches if match["lane"] == "translation"]
    items = [
        {
            "index": match["index"],
            "source": next(
                (
                    source_match["actual"]
                    for source_match in matches
                    if source_match["index"] == match["index"] and source_match["lane"] == "source"
                ),
                "",
            ),
            "human_reference": match["expected"],
            "candidate": match["actual"],
            "source_language": next(
                (
                    source_match["language"]
                    for source_match in matches
                    if source_match["index"] == match["index"] and source_match["lane"] == "source"
                ),
                "",
            ),
            "target_language": match["language"],
            "expected_speaker_route": match["side"],
            "candidate_speaker_route": match["side"] if match["actual"] else "missing",
        }
        for match in translation_matches
    ]
    category = {"type": "string", "enum": ["pass", "minor", "critical"]}
    result_schema = {
        "type": "object",
        "properties": {
            "index": {"type": "integer"},
            "acceptable": {"type": "boolean"},
            "meaning": category,
            "omissions": category,
            "hallucinations": category,
            "entities": category,
            "numbers": category,
            "negation": category,
            "tone": category,
            "speaker_route": category,
            "notes": {"type": "string"},
        },
        "required": [
            "index", "acceptable", "meaning", "omissions", "hallucinations", "entities",
            "numbers", "negation", "tone", "speaker_route", "notes",
        ],
        "additionalProperties": False,
    }
    schema = {
        "type": "object",
        "properties": {"results": {"type": "array", "items": result_schema}},
        "required": ["results"],
        "additionalProperties": False,
    }
    payload = {
        "model": model,
        "reasoning": {"effort": "low", "context": "current_turn"},
        "store": False,
        "input": [
            {
                "role": "system",
                "content": (
                    "Judge live-conversation translations for semantic faithfulness. Compare the spoken "
                    "source, human reference, candidate, and speaker route. Mark each category pass, minor, "
                    "or critical. A translation is acceptable only if it preserves the intended meaning with "
                    "no critical omission, hallucination, entity, number, negation, tone, or speaker-route error. "
                    "Natural paraphrases are acceptable. Do not reward character resemblance."
                ),
            },
            {"role": "user", "content": json.dumps({"turns": items}, ensure_ascii=False)},
        ],
        "text": {
            "format": {
                "type": "json_schema",
                "name": "translation_semantic_judgments",
                "strict": True,
                "schema": schema,
            }
        },
    }
    request = urllib.request.Request(
        "https://api.openai.com/v1/responses",
        data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
        headers={"Authorization": f"Bearer {api_key}", "Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urllib.request.urlopen(request, timeout=180) as response:
            response_object = json.loads(response.read().decode("utf-8"))
    except (urllib.error.URLError, urllib.error.HTTPError, TimeoutError) as exc:
        raise RuntimeError(f"semantic translation judge request failed: {exc}") from exc
    output_text = None
    for output in response_object.get("output", []):
        for content in output.get("content", []):
            if content.get("type") == "output_text":
                output_text = content.get("text")
                break
        if output_text:
            break
    if response_object.get("status") != "completed" or not output_text:
        raise RuntimeError("semantic translation judge returned an incomplete response")
    judged = json.loads(output_text).get("results", [])
    expected_indexes = {item["index"] for item in items}
    returned_indexes = {item.get("index") for item in judged}
    if returned_indexes != expected_indexes:
        raise RuntimeError("semantic translation judge did not return exactly one result per turn")
    return judged


def main():
    parser = argparse.ArgumentParser(description="Score a two-person iPad smoke log against generated dialog references.")
    parser.add_argument("--log", required=True, type=Path)
    parser.add_argument("--reference", required=True, type=Path)
    parser.add_argument("--sequence", required=True)
    parser.add_argument("--source-language", required=True)
    parser.add_argument("--target-language", required=True)
    parser.add_argument("--score-json", type=Path)
    parser.add_argument("--min-source-accuracy", type=float, default=55.0)
    parser.add_argument("--min-turn-source-accuracy", type=float, default=0.0)
    parser.add_argument("--semantic-judge", action="store_true")
    parser.add_argument("--require-semantic-judge", action="store_true")
    parser.add_argument("--semantic-judge-model", default="gpt-6.2-sol")
    parser.add_argument("--min-semantically-acceptable", type=float, default=95.0)
    parser.add_argument("--max-entry-gap", type=float, default=35.0)
    parser.add_argument("--max-audio-chunk-gap", type=float, default=12.0)
    parser.add_argument("--max-stable-p95", type=float, default=3.0)
    parser.add_argument("--fail-on-first-word-drop", action="store_true")
    args = parser.parse_args()

    events = load_jsonl(args.log)
    manifest, reference_by_clip = load_reference(args.reference)
    played = played_turns(events, args.sequence, reference_by_clip)
    if not played:
        raise SystemExit(f"No speaker_test.audio.played events found for sequence {args.sequence!r}.")

    started_at = speaker_start_timestamp(events, args.sequence, played[0]["timestamp"] - 12.0)
    windows = turn_windows(played, started_at)
    candidates = entry_candidates(events)
    canonical_turns = latest_canonical_snapshot(events)
    matches, missing_matches = match_canonical_turns(
        windows,
        canonical_turns,
        args.source_language,
        args.target_language,
    )
    first_word_drops = []
    for match in matches:
        if match["lane"] == "source":
            drop = source_initial_drop(match["expected"], match["actual"], match["language"])
            if drop is not None:
                first_word_drops.append({**match, **drop})

    source_summary = summarize_scores(matches, "source")
    translation_summary = summarize_scores(matches, "translation")
    stream_reports = stream_gap_report(
        candidates,
        windows,
        args.source_language,
        args.target_language,
        args.max_entry_gap,
    )
    active_start = min(window["window_start"] for window in windows)
    active_end = max(window["timestamp"] + 10.0 for window in windows)
    audio_report = audio_chunk_report(events, active_start, active_end, args.max_audio_chunk_gap)
    latency = latency_report(events, played, args.source_language, args.target_language)
    canonical_structure = canonical_structure_report(
        canonical_turns,
        args.source_language,
        args.target_language,
    )
    semantic_judgments = []
    semantic_judge_error = None
    if args.semantic_judge or args.require_semantic_judge:
        api_key = os.environ.get("OPENAI_API_KEY", "").strip()
        if not api_key:
            semantic_judge_error = "OPENAI_API_KEY is required for semantic translation judging"
        else:
            try:
                semantic_judgments = semantic_translation_judge(
                    matches,
                    model=args.semantic_judge_model,
                    api_key=api_key,
                )
            except (RuntimeError, json.JSONDecodeError) as exc:
                semantic_judge_error = str(exc)
    semantically_acceptable_percent = percent(
        average([1.0 if judgment.get("acceptable") else 0.0 for judgment in semantic_judgments])
    ) if semantic_judgments else None

    failures = []
    if percent(source_summary["average"]) < args.min_source_accuracy:
        failures.append(
            f"source average {percent(source_summary['average'])}% < {args.min_source_accuracy:.1f}%"
        )
    low_source_matches = [
        match
        for match in matches
        if match["lane"] == "source" and percent(match["score"]) < args.min_turn_source_accuracy
    ]
    if low_source_matches:
        failures.append(
            f"{len(low_source_matches)} source turn(s) below {args.min_turn_source_accuracy:.1f}% accuracy"
        )
    if args.require_semantic_judge and semantic_judge_error:
        failures.append(semantic_judge_error)
    if semantic_judgments and semantically_acceptable_percent < args.min_semantically_acceptable:
        failures.append(
            f"semantically acceptable translations {semantically_acceptable_percent}% "
            f"< {args.min_semantically_acceptable:.1f}%"
        )
    critical_semantic_judgments = [
        judgment
        for judgment in semantic_judgments
        if any(
            judgment.get(category) == "critical"
            for category in (
                "meaning", "omissions", "hallucinations", "entities", "numbers", "negation",
                "tone", "speaker_route",
            )
        )
    ]
    if critical_semantic_judgments:
        failures.append(f"{len(critical_semantic_judgments)} critical semantic translation error(s)")
    if missing_matches:
        failures.append(f"{len(missing_matches)} expected lane matches had no candidate text")
    if args.fail_on_first_word_drop and first_word_drops:
        failures.append(f"{len(first_word_drops)} source first-word drop(s)")
    failed_streams = [report for report in stream_reports if report["failed"]]
    if failed_streams:
        failures.append(f"{len(failed_streams)} stream gap failure(s)")
    if audio_report["failed"]:
        failures.append(
            f"audio chunk gap/suppression failure: max gap {audio_report['max_gap']:.1f}s, "
            f"suppressed chunks {audio_report['suppressed_count']}"
        )
    if latency["stable_count"] < len(played):
        failures.append(f"stable latency instrumentation represented {latency['stable_count']}/{len(played)} turns")
    elif latency["stable_p95_seconds"] > args.max_stable_p95:
        failures.append(f"stable turn p95 {latency['stable_p95_seconds']:.2f}s > {args.max_stable_p95:.2f}s")
    if canonical_structure["route_errors"]:
        failures.append(f"{len(canonical_structure['route_errors'])} cross-speaker canonical route(s)")
    if canonical_structure["missing_translations"]:
        failures.append(f"{len(canonical_structure['missing_translations'])} canonical turn(s) missing translation")
    if canonical_structure["translation_language_errors"]:
        failures.append(f"{len(canonical_structure['translation_language_errors'])} canonical translation language error(s)")
    if canonical_structure["unresolved_bilingual_merges"]:
        failures.append(
            f"{len(canonical_structure['unresolved_bilingual_merges'])} unresolved bilingual canonical merge(s)"
        )
    if canonical_structure["turn_count"] != len(played):
        failures.append(
            f"canonical turn count {canonical_structure['turn_count']} != played turn count {len(played)}"
        )

    summary = {
        "manifest": manifest.get("name"),
        "sequence": args.sequence,
        "source_language": args.source_language,
        "target_language": args.target_language,
        "played_count": len(played),
        "source_accuracy": {
            **source_summary,
            "average_percent": percent(source_summary["average"]),
            "minimum_percent": percent(source_summary["minimum"]),
        },
        "translation_accuracy": {
            **translation_summary,
            "average_percent": percent(translation_summary["average"]),
            "minimum_percent": percent(translation_summary["minimum"]),
        },
        "semantic_translation": {
            "model": args.semantic_judge_model if semantic_judgments else None,
            "acceptable_percent": semantically_acceptable_percent,
            "error": semantic_judge_error,
            "critical_count": len(critical_semantic_judgments),
            "judgments": semantic_judgments,
        },
        "first_word_drops": first_word_drops,
        "low_source_matches": low_source_matches,
        "missing_matches": missing_matches,
        "stream_gaps": stream_reports,
        "audio_chunks": audio_report,
        "latency": latency,
        "canonical_structure": canonical_structure,
        "matches": matches,
        "failures": failures,
    }

    print(f"Scored {len(played)} played dialog turns from {args.sequence}.")
    print(
        "Source accuracy: "
        f"avg {summary['source_accuracy']['average_percent']}%, "
        f"min {summary['source_accuracy']['minimum_percent']}%."
    )
    print(
        "Translation character resemblance (diagnostic only): "
        f"avg {summary['translation_accuracy']['average_percent']}%, "
        f"min {summary['translation_accuracy']['minimum_percent']}%."
    )
    if semantic_judgments:
        print(
            "Semantically acceptable translations: "
            f"{semantically_acceptable_percent}% ({len(semantic_judgments)} judged); "
            f"critical errors {len(critical_semantic_judgments)}."
        )
        worst = sorted(
            semantic_judgments,
            key=lambda judgment: (
                sum(
                    2 if judgment.get(category) == "critical" else 1 if judgment.get(category) == "minor" else 0
                    for category in (
                        "meaning", "omissions", "hallucinations", "entities", "numbers", "negation",
                        "tone", "speaker_route",
                    )
                ),
                not judgment.get("acceptable", False),
            ),
            reverse=True,
        )
        print("Worst semantic turns for manual review:")
        for judgment in worst[:5]:
            print(f"  index {judgment.get('index')}: {judgment.get('notes', '')}")
    elif semantic_judge_error:
        print(f"Semantic translation judge skipped/failed: {semantic_judge_error}")
    print(
        "Audio chunk continuity: "
        f"{audio_report['event_count']} diagnostics, max gap {audio_report['max_gap']:.1f}s, "
        f"suppressed {audio_report['suppressed_count']}."
    )
    print(
        f"Stable canonical latency p95: {latency['stable_p95_seconds']}s "
        f"({latency['stable_count']}/{len(played)} represented)."
    )
    print(
        "Canonical structure: "
        f"{canonical_structure['turn_count']} turns, "
        f"{len(canonical_structure['route_errors'])} route errors, "
        f"{len(canonical_structure['missing_translations'])} missing translations, "
        f"{len(canonical_structure['translation_language_errors'])} translation language errors, "
        f"{len(canonical_structure['unresolved_bilingual_merges'])} bilingual merges."
    )

    worst_stream = max(stream_reports, key=lambda report: report["max_gap"]) if stream_reports else None
    if worst_stream:
        print(f"Worst listener stream gap: {worst_stream['stream']} {worst_stream['max_gap']:.1f}s.")

    if first_word_drops:
        print(f"Source first-word drops: {len(first_word_drops)}")
        for drop in first_word_drops[:5]:
            print(
                f"  index {drop['index']} {drop['clip']}: expected first "
                f"{drop['expected_first_word']!r}, actual starts {drop['actual_first_word']!r}; "
                f"actual={drop['actual']!r}"
            )
    else:
        print("Source first-word drops: 0")

    if failed_streams:
        print("Stream gap failures:")
        for report in failed_streams:
            print(
                f"  {report['stream']}: {report['max_gap']:.1f}s "
                f"({report['event_count']} events)"
            )

    if low_source_matches:
        print("Low source accuracy turns:")
        for match in low_source_matches[:8]:
            print(
                f"  index {match['index']} {match['clip']}: "
                f"{match['score_percent']}%; actual={match['actual']!r}"
            )

    if missing_matches:
        print("Missing lane matches:")
        for match in missing_matches[:8]:
            print(f"  index {match['index']} {match['side']}/{match['lane']}/{match['language']} {match['clip']}")

    if args.score_json:
        args.score_json.parent.mkdir(parents=True, exist_ok=True)
        args.score_json.write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print(f"Score JSON: {args.score_json}")

    if failures:
        print("Failures:", "; ".join(failures), file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

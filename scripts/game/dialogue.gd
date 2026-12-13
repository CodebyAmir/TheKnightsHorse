# Subtitle queue: one line at a time, typed out, with a little voice blip per syllable.
# Use as:  const DialogueM = preload("res://scripts/game/dialogue.gd")
#
# Priority: 0 = small talk (dropped if busy), 1 = normal, 2 = story (clears small talk).
#
# SubtitleView is any object with:
#   show_line(who: String, name: String, text: String), reveal(chars: int), hide_line()
extends RefCounted

const LinesM = preload("res://scripts/game/lines.gd")
const M = preload("res://scripts/core/mathx.gd")

const CPS := 42.0


class Dialogue:
	# Queued: {"line": Line, "priority": int, "then": Callable or null}
	var _queue: Array = []
	var _current = null
	var _shown := 0.0
	var _hold := 0.0
	var _last_blip := 0
	var _gap := 0.0
	var _recent: Array = []
	var view = null

	## Seconds since the last line finished.
	var quiet := 0.0

	## Who is speaking right now, if anyone (null when nobody is).
	func speaker():
		if _current != null and _shown < _current.line.text.length():
			return _current.line.who
		return null

	func busy() -> bool:
		return _current != null or _queue.size() > 0

	func say(lines, priority: int = 1, then = null) -> void:
		var list: Array = lines if lines is Array else [lines]
		if list.is_empty():
			return
		if priority == 0 and busy():
			return
		if priority >= 1:
			# Something new has happened. Lines still waiting from earlier moments are stale
			# by now, so drop them (unless something is waiting on them) and wrap up the
			# current line briskly. A fast player should never hear about chickens at the river.
			var kept: Array = []
			for q in _queue:
				if q.then != null or q.priority > priority:
					kept.append(q)
			_queue = kept
			var c = _current
			if c != null and c.then == null:
				if c.priority < priority:
					_finish_current(false)
				elif c.priority == priority:
					_hold = minf(_hold, 0.9)
		for i in list.size():
			_queue.append({"line": list[i], "priority": priority, "then": then if i == list.size() - 1 else null})

	## Pick a line (or exchange) from a pool, avoiding the ones heard most recently.
	func say_one(pool: Array, priority: int = 1) -> void:
		var fresh: Array = []
		for p in pool:
			if not (_key(p) in _recent):
				fresh.append(p)
		var choice = M.pick(fresh if fresh.size() > 0 else pool)
		if priority == 0 and busy():
			return
		_recent.append(_key(choice))
		if _recent.size() > 14:
			_recent.pop_front()
		say(choice, priority)

	func _key(p) -> String:
		return p[0].text if p is Array else p.text

	func clear() -> void:
		_queue = []
		_finish_current(false)

	## Skip to the end of the current line, or on to the next one.
	func skip() -> void:
		if _current == null:
			return
		var n: int = _current.line.text.length()
		if _shown < n:
			_shown = n
			if view != null:
				view.reveal(n)
		else:
			_hold = 0.0

	func _finish_current(run_then: bool) -> void:
		var c = _current
		_current = null
		if view != null:
			view.hide_line()
		if c != null and run_then and c.then != null:
			c.then.call()

	func update(dt: float) -> void:
		if _current == null:
			quiet += dt
			_gap -= dt
			if _queue.size() > 0 and _gap <= 0:
				_current = _queue.pop_front()
				_shown = 0.0
				_last_blip = 0
				var l = _current.line
				var who: String = l.who
				var text: String = l.text
				var label = l.get("name")
				if label == null:
					label = LinesM.NAMES.knight if who == "knight" else (LinesM.NAMES.horse if who == "horse" else "")
				if view != null:
					view.show_line(who, label, text)
				if who == "horse":
					Audio.thought()
				_hold = 1.15 + text.length() * 0.042
				quiet = 0.0
			return
		var line = _current.line
		var length: int = line.text.length()
		if _shown < length:
			var before := int(floor(_shown))
			_shown = minf(length, _shown + CPS * dt)
			var now := int(floor(_shown))
			if now != before:
				if view != null:
					view.reveal(now)
				# A blip every few letters, skipping spaces and punctuation.
				if line.who != "horse" and now - _last_blip >= 3:
					var ch: int = line.text.unicode_at(now - 1)
					if ch > 64:
						Audio.blip("knight" if line.who == "knight" else ("bandit" if line.who == "bandit" else "npc"), ch + now)
						_last_blip = now
		else:
			# Don't dawdle when more is waiting to be said.
			_hold -= dt * (1.35 if _queue.size() > 0 else 1.0)
			if _hold <= 0:
				_finish_current(true)
				_gap = 0.22

# Chess Analyzer — Offline-First Chess.com Game Review App (Flutter)

A cross-platform mobile application (Android & iOS) built with **Flutter** that syncs games from the Chess.com Public API, runs local **Stockfish** analysis on-device in a background `Isolate`, classifies every move, and generates plain-English coaching explanations using a **100% deterministic rule + template engine**.

## Core Constraints

- **No LLMs, no external AI APIs, no backend server.** The only network call is syncing PGNs from the Chess.com Public API.
- **Offline-first:** All analysis, commentary, review, and insights work completely offline after sync.
- **Non-blocking UI:** Stockfish and PGN parsing run off the main UI thread.
- **Re-renderable commentary:** Structured motif facts (`MotifFact` JSON) are stored in SQLite so coaching copy can evolve without re-analyzing games.

## Tech Stack

- **UI / Board:** `chessground`, `fl_chart`, `flutter_riverpod`
- **Chess Logic:** `dartchess`
- **Engine:** `multistockfish` (or `stockfish`) via Dart FFI
- **Local Storage:** `drift`, `sqlite3_flutter_libs`, `path_provider`
- **Networking:** `http`

## Phased Roadmap

1. **Phase 1:** Project scaffold, Drift SQLite schema (`games`, `moves`), Chess.com Public API sync, and Home screen.
2. **Phase 2:** On-device Stockfish Isolate worker (`MultiPV 2`), bundled `eco_openings.json`, move classification & accuracy engine, and progress streaming.
3. **Phase 3:** Deterministic 3-timeline `dartchess` motif detector, `coach_templates.json`, and template realizer.
4. **Phase 4:** Interactive Game Review screen (board, arrows/badges, eval bar, tappable eval graph, coach card, Show Best Line, Retry Mistake mode).
5. **Phase 5:** Insights dashboard (accuracy trends, opening/phase blunder breakdown) and personal Mistake Puzzles trainer.

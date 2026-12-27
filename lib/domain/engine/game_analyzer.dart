import 'dart:async';
import 'dart:math' as math;

import 'package:drift/drift.dart';

import '../../core/constants/classification_thresholds.dart';
import '../../core/utils/win_probability.dart';
import '../../data/db/app_database.dart' hide Move;
import '../coach/classifier.dart';
import '../coach/eco_book.dart';
import '../coach/motif_detector.dart';
import '../models/engine_eval.dart';
import '../models/move_classification.dart';
import 'chess_rules.dart';
import 'pgn_isolate_runner.dart';
import 'stockfish_isolate.dart';

export 'chess_rules.dart' show ParsedPly;

/// Immutable foreground analysis progress event.
class AnalysisProgress {
  const AnalysisProgress({
    required this.gameId,
    required this.currentPly,
    required this.totalPlies,
  });

  final int gameId;
  final int currentPly;
  final int totalPlies;

  /// Completion fraction in `[0.0, 1.0]`.
  double get fraction {
    if (totalPlies <= 0) return 0.0;
    return (currentPly / totalPlies).clamp(0.0, 1.0).toDouble();
  }

  @override
  String toString() =>
      'AnalysisProgress(gameId: $gameId, ply: $currentPly/$totalPlies)';
}

/// Summary returned after a game completes full analysis.
class GameAnalysisResult {
  const GameAnalysisResult({
    required this.gameId,
    required this.totalPlies,
    required this.whiteAccuracy,
    required this.blackAccuracy,
    this.ecoEntry,
  });

  final int gameId;
  final int totalPlies;
  final double whiteAccuracy;
  final double blackAccuracy;
  final EcoEntry? ecoEntry;
}

/// Function that parses a PGN string into mainline plies (off main thread by default).
typedef PgnParseRunner = Future<List<ParsedPly>> Function(String pgn);

/// Orchestrates PGN parsing, ECO book lookup, Stockfish MultiPV evaluation,
/// deterministic move classification, progress streaming, cancellation, and
/// SQLite persistence.
class GameAnalyzer {
  GameAnalyzer({
    required AppDatabase database,
    required ChessEngine engine,
    EcoBook? ecoBook,
    MotifDetector? motifDetector,
    PgnParseRunner? pgnParseRunner,
  })  : _db = database,
        _engine = engine,
        _ecoBook = ecoBook ?? EcoBook.empty(),
        _motifDetector = motifDetector ?? const MotifDetector(),
        _pgnParseRunner = pgnParseRunner ??
            ((pgn) => runOffMainThread(() => parsePgnMainline(pgn)));

  final AppDatabase _db;
  final ChessEngine _engine;
  final EcoBook _ecoBook;
  final MotifDetector _motifDetector;
  final PgnParseRunner _pgnParseRunner;

  final StreamController<AnalysisProgress> _progressController =
      StreamController<AnalysisProgress>.broadcast();

  bool _cancelled = false;
  bool _isRunning = false;

  /// Broadcast stream of ply-by-ply analysis progress events.
  Stream<AnalysisProgress> get progressStream => _progressController.stream;

  /// Whether an analysis is currently active.
  bool get isRunning => _isRunning;

  /// Immediately cancels any active game analysis and stops the engine.
  void cancel() {
    _cancelled = true;
    _engine.cancelCurrent();
  }

  /// Releases stream resources.
  Future<void> dispose() async {
    cancel();
    if (!_progressController.isClosed) {
      await _progressController.close();
    }
  }

  /// Analyzes [game] ply-by-ply, streaming [AnalysisProgress] updates and
  /// persisting results to SQLite upon completion.
  ///
  /// Returns `null` if cancelled before completion.
  Future<GameAnalysisResult?> analyzeGame(
    Game game, {
    void Function(AnalysisProgress progress)? onProgress,
    int depth = 15,
    int movetimeMs = 250,
  }) async {
    _cancelled = false;
    _isRunning = true;

    try {
      await _db.updateAnalysisStatus(game.id, 'running');

      final plies = await _pgnParseRunner(game.pgn);
      if (_cancelled) {
        await _db.updateAnalysisStatus(game.id, 'pending');
        return null;
      }

      if (plies.isEmpty) {
        await _db.saveGameAnalysis(
          gameId: game.id,
          whiteAccuracy: 100.0,
          blackAccuracy: 100.0,
          moveEntries: const <MovesCompanion>[],
          status: 'done',
        );
        return GameAnalysisResult(
          gameId: game.id,
          totalPlies: 0,
          whiteAccuracy: 100.0,
          blackAccuracy: 100.0,
        );
      }

      await _engine.initialize();

      final moveEntries = <MovesCompanion>[];
      final whiteWinPcts = <double>[50.0];
      final allMoveAccuracies = <({bool isWhite, double accuracy})>[];

      EcoEntry? lastEcoMatch;
      var stillInBook = true;
      EngineEval? cachedEvalBefore;
      double? prevWinPctDrop;

      for (var i = 0; i < plies.length; i++) {
        if (_cancelled) {
          await _db.updateAnalysisStatus(game.id, 'pending');
          return null;
        }

        final ply = plies[i];
        final progress = AnalysisProgress(
          gameId: game.id,
          currentPly: ply.ply,
          totalPlies: plies.length,
        );
        if (!_progressController.isClosed) {
          _progressController.add(progress);
        }
        onProgress?.call(progress);

        final ecoEntry =
            (stillInBook && ply.ply <= ClassificationThresholds.bookMaxPly)
                ? _ecoBook.lookup(ply.fenAfter)
                : null;
        if (ecoEntry != null) {
          lastEcoMatch = ecoEntry;
        } else {
          stillInBook = false;
        }

        if (ecoEntry != null &&
            ply.ply <= ClassificationThresholds.bookMaxPly) {
          // Opening book shortcut: skip engine evaluation for known book plies.
          cachedEvalBefore = null;
          const acc = 100.0;
          whiteWinPcts.add(50.0);
          allMoveAccuracies.add((isWhite: ply.isWhiteMove, accuracy: acc));

          final bookMotif = _motifDetector.detect(
            fenBefore: ply.fenBefore,
            fenAfter: ply.fenAfter,
            uciMove: ply.uciMove,
            sanMove: ply.sanMove,
            isWhiteMove: ply.isWhiteMove,
            classification: MoveClassification.book,
            bestMoveUci: ply.uciMove,
            bestMoveSan: ply.sanMove,
            openingName: ecoEntry.name,
            ecoCode: ecoEntry.eco,
          );

          moveEntries.add(
            MovesCompanion.insert(
              gameId: game.id,
              ply: ply.ply,
              fenBefore: ply.fenBefore,
              fenAfter: ply.fenAfter,
              uciMove: ply.uciMove,
              sanMove: ply.sanMove,
              bestMoveUci: Value(ply.uciMove),
              bestMoveSan: Value(ply.sanMove),
              winPctDrop: 0.0,
              moveAccuracy: acc,
              classification: MoveClassification.book.dbValue,
              motifFactsJson: Value(bookMotif.toJsonString()),
            ),
          );
          prevWinPctDrop = 0.0;
          continue;
        }

        final evalBefore = cachedEvalBefore ??
            await _engine.evaluate(
              ply.fenBefore,
              depth: depth,
              movetimeMs: movetimeMs,
            );
        if (_cancelled) {
          await _db.updateAnalysisStatus(game.id, 'pending');
          return null;
        }

        final evalAfter = await _engine.evaluate(
          ply.fenAfter,
          depth: depth,
          movetimeMs: movetimeMs,
        );
        if (_cancelled) {
          await _db.updateAnalysisStatus(game.id, 'pending');
          return null;
        }

        // Reuse this ply's post-move evaluation as the next ply's pre-move eval.
        cachedEvalBefore = evalAfter;

        final cpBeforeWhite = evalToWhiteCp(
          cpWhite: evalBefore.primary.cpWhite,
          mateWhite: evalBefore.primary.mateWhite,
          isWhiteToMove: ply.isWhiteMove,
        );
        final cpAfterWhite = evalToWhiteCp(
          cpWhite: evalAfter.primary.cpWhite,
          mateWhite: evalAfter.primary.mateWhite,
          isWhiteToMove: !ply.isWhiteMove,
        );

        final preWinPct = playerWinPct(
          cpBeforeWhite,
          isWhite: ply.isWhiteMove,
        );
        final postWinPct = playerWinPct(
          cpAfterWhite,
          isWhite: ply.isWhiteMove,
        );
        final isEngineBestMove = evalBefore.bestMoveUci.isNotEmpty &&
            ply.uciMove.toLowerCase() == evalBefore.bestMoveUci.toLowerCase();
        final drop = isEngineBestMove
            ? 0.0
            : math.max(0.0, preWinPct - postWinPct);
        final acc = moveAccuracy(drop);

        final multiPvGap = MoveClassifier.computeMultiPvGap(
          isWhiteMove: ply.isWhiteMove,
          bestCpWhite: evalBefore.primary.cpWhite,
          bestMateWhite: evalBefore.primary.mateWhite,
          secondBestCpWhite: evalBefore.secondary?.cpWhite,
          secondBestMateWhite: evalBefore.secondary?.mateWhite,
        );

        final classification = MoveClassifier.classify(
          ply: ply.ply,
          fenBefore: ply.fenBefore,
          uciMove: ply.uciMove,
          isWhiteMove: ply.isWhiteMove,
          winPctDrop: drop,
          preMoveWinPct: preWinPct,
          ecoEntry: ecoEntry,
          bestMoveUci: evalBefore.bestMoveUci,
          multiPvWinPctGap: multiPvGap,
          opponentPrevWinPctDrop: prevWinPctDrop,
        );

        whiteWinPcts.add(cpToWinPct(cpAfterWhite));
        allMoveAccuracies.add((isWhite: ply.isWhiteMove, accuracy: acc));

        final bestMoveUci =
            evalBefore.bestMoveUci.isNotEmpty ? evalBefore.bestMoveUci : null;
        final bestMoveSan = bestMoveUci != null
            ? uciToSan(ply.fenBefore, bestMoveUci)
            : null;
        final bestPvUci = evalBefore.primary.pvUci.isNotEmpty
            ? evalBefore.primary.pvUci.join(' ')
            : null;
        final refutationPvUci = evalAfter.primary.pvUci.isNotEmpty
            ? evalAfter.primary.pvUci.join(' ')
            : null;

        final motifFact = _motifDetector.detect(
          fenBefore: ply.fenBefore,
          fenAfter: ply.fenAfter,
          uciMove: ply.uciMove,
          sanMove: ply.sanMove,
          isWhiteMove: ply.isWhiteMove,
          classification: classification,
          bestMoveUci: bestMoveUci,
          bestMoveSan: bestMoveSan,
          mateEvalBefore: evalBefore.primary.mateWhite,
          mateEvalAfter: evalAfter.primary.mateWhite,
          cpEvalBefore: evalBefore.primary.cpWhite,
          cpEvalAfter: evalAfter.primary.cpWhite,
          bestPvUci: evalBefore.primary.pvUci,
          refutationPvUci: evalAfter.primary.pvUci,
        );

        moveEntries.add(
          MovesCompanion.insert(
            gameId: game.id,
            ply: ply.ply,
            fenBefore: ply.fenBefore,
            fenAfter: ply.fenAfter,
            uciMove: ply.uciMove,
            sanMove: ply.sanMove,
            bestMoveUci: Value(bestMoveUci),
            bestMoveSan: Value(bestMoveSan),
            cpEvalBefore: Value(evalBefore.primary.cpWhite),
            mateEvalBefore: Value(evalBefore.primary.mateWhite),
            cpEvalAfter: Value(evalAfter.primary.cpWhite),
            mateEvalAfter: Value(evalAfter.primary.mateWhite),
            secondBestCp: Value(evalBefore.secondary?.cpWhite),
            secondBestMate: Value(evalBefore.secondary?.mateWhite),
            bestPvUci: Value(bestPvUci),
            refutationPvUci: Value(refutationPvUci),
            winPctDrop: drop,
            moveAccuracy: acc,
            classification: classification.dbValue,
            motifFactsJson: Value(motifFact.toJsonString()),
          ),
        );

        prevWinPctDrop = drop;
      }

      if (_cancelled) {
        await _db.updateAnalysisStatus(game.id, 'pending');
        return null;
      }

      final whiteAvg = lichessGameAccuracy(
        whiteWinPcts: whiteWinPcts,
        moveAccuracies: allMoveAccuracies,
        forWhite: true,
      );
      final blackAvg = lichessGameAccuracy(
        whiteWinPcts: whiteWinPcts,
        moveAccuracies: allMoveAccuracies,
        forWhite: false,
      );

      final missingOpeningName =
          game.openingName == null || game.openingName!.trim().isEmpty;
      final missingEcoCode =
          game.ecoCode == null || game.ecoCode!.trim().isEmpty;

      await _db.saveGameAnalysis(
        gameId: game.id,
        whiteAccuracy: whiteAvg,
        blackAccuracy: blackAvg,
        moveEntries: moveEntries,
        openingName: missingOpeningName ? lastEcoMatch?.name : null,
        ecoCode: missingEcoCode ? lastEcoMatch?.eco : null,
        status: 'done',
      );

      return GameAnalysisResult(
        gameId: game.id,
        totalPlies: plies.length,
        whiteAccuracy: whiteAvg,
        blackAccuracy: blackAvg,
        ecoEntry: lastEcoMatch,
      );
    } on EngineCancelledException {
      await _db.updateAnalysisStatus(game.id, 'pending');
      return null;
    } catch (_) {
      if (_cancelled) {
        await _db.updateAnalysisStatus(game.id, 'pending');
        return null;
      }
      await _db.updateAnalysisStatus(game.id, 'failed');
      rethrow;
    } finally {
      _isRunning = false;
    }
  }

  /// Parses [pgn] off the main thread on native platforms (via `Isolate.run`)
  /// and asynchronously on Web.
  static Future<List<ParsedPly>> parsePgnOffMainThread(String pgn) {
    return runOffMainThread(() => parsePgnMainline(pgn));
  }

  /// Parses [pgn] into an ordered list of mainline [ParsedPly] entries.
  static List<ParsedPly> parsePgnMainline(String pgn) {
    return parsePgnMainlineRules(pgn);
  }

  /// Converts a standard [uciMove] into SAN from [fenBefore], or returns `null`
  /// if the move cannot be parsed legally.
  static String? uciToSan(String fenBefore, String uciMove) {
    return uciToSanRules(fenBefore, uciMove);
  }
}

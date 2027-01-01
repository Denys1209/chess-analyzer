// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'app_database.dart';

// ignore_for_file: type=lint
class $GamesTable extends Games with TableInfo<$GamesTable, Game> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $GamesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
      'id', aliasedName, false,
      hasAutoIncrement: true,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('PRIMARY KEY AUTOINCREMENT'));
  static const VerificationMeta _chesscomUrlMeta =
      const VerificationMeta('chesscomUrl');
  @override
  late final GeneratedColumn<String> chesscomUrl = GeneratedColumn<String>(
      'chesscom_url', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'));
  static const VerificationMeta _usernameMeta =
      const VerificationMeta('username');
  @override
  late final GeneratedColumn<String> username = GeneratedColumn<String>(
      'username', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _userColorMeta =
      const VerificationMeta('userColor');
  @override
  late final GeneratedColumn<String> userColor = GeneratedColumn<String>(
      'user_color', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _whitePlayerMeta =
      const VerificationMeta('whitePlayer');
  @override
  late final GeneratedColumn<String> whitePlayer = GeneratedColumn<String>(
      'white_player', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _blackPlayerMeta =
      const VerificationMeta('blackPlayer');
  @override
  late final GeneratedColumn<String> blackPlayer = GeneratedColumn<String>(
      'black_player', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _whiteRatingMeta =
      const VerificationMeta('whiteRating');
  @override
  late final GeneratedColumn<int> whiteRating = GeneratedColumn<int>(
      'white_rating', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _blackRatingMeta =
      const VerificationMeta('blackRating');
  @override
  late final GeneratedColumn<int> blackRating = GeneratedColumn<int>(
      'black_rating', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _resultMeta = const VerificationMeta('result');
  @override
  late final GeneratedColumn<String> result = GeneratedColumn<String>(
      'result', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _timeControlMeta =
      const VerificationMeta('timeControl');
  @override
  late final GeneratedColumn<String> timeControl = GeneratedColumn<String>(
      'time_control', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _timeClassMeta =
      const VerificationMeta('timeClass');
  @override
  late final GeneratedColumn<String> timeClass = GeneratedColumn<String>(
      'time_class', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _openingNameMeta =
      const VerificationMeta('openingName');
  @override
  late final GeneratedColumn<String> openingName = GeneratedColumn<String>(
      'opening_name', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _ecoCodeMeta =
      const VerificationMeta('ecoCode');
  @override
  late final GeneratedColumn<String> ecoCode = GeneratedColumn<String>(
      'eco_code', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _playedAtMeta =
      const VerificationMeta('playedAt');
  @override
  late final GeneratedColumn<int> playedAt = GeneratedColumn<int>(
      'played_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _pgnMeta = const VerificationMeta('pgn');
  @override
  late final GeneratedColumn<String> pgn = GeneratedColumn<String>(
      'pgn', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _analysisStatusMeta =
      const VerificationMeta('analysisStatus');
  @override
  late final GeneratedColumn<String> analysisStatus = GeneratedColumn<String>(
      'analysis_status', aliasedName, false,
      type: DriftSqlType.string,
      requiredDuringInsert: false,
      defaultValue: const Constant('pending'));
  static const VerificationMeta _whiteAccuracyMeta =
      const VerificationMeta('whiteAccuracy');
  @override
  late final GeneratedColumn<double> whiteAccuracy = GeneratedColumn<double>(
      'white_accuracy', aliasedName, true,
      type: DriftSqlType.double, requiredDuringInsert: false);
  static const VerificationMeta _blackAccuracyMeta =
      const VerificationMeta('blackAccuracy');
  @override
  late final GeneratedColumn<double> blackAccuracy = GeneratedColumn<double>(
      'black_accuracy', aliasedName, true,
      type: DriftSqlType.double, requiredDuringInsert: false);
  @override
  List<GeneratedColumn> get $columns => [
        id,
        chesscomUrl,
        username,
        userColor,
        whitePlayer,
        blackPlayer,
        whiteRating,
        blackRating,
        result,
        timeControl,
        timeClass,
        openingName,
        ecoCode,
        playedAt,
        pgn,
        analysisStatus,
        whiteAccuracy,
        blackAccuracy
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'games';
  @override
  VerificationContext validateIntegrity(Insertable<Game> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('chesscom_url')) {
      context.handle(
          _chesscomUrlMeta,
          chesscomUrl.isAcceptableOrUnknown(
              data['chesscom_url']!, _chesscomUrlMeta));
    } else if (isInserting) {
      context.missing(_chesscomUrlMeta);
    }
    if (data.containsKey('username')) {
      context.handle(_usernameMeta,
          username.isAcceptableOrUnknown(data['username']!, _usernameMeta));
    } else if (isInserting) {
      context.missing(_usernameMeta);
    }
    if (data.containsKey('user_color')) {
      context.handle(_userColorMeta,
          userColor.isAcceptableOrUnknown(data['user_color']!, _userColorMeta));
    } else if (isInserting) {
      context.missing(_userColorMeta);
    }
    if (data.containsKey('white_player')) {
      context.handle(
          _whitePlayerMeta,
          whitePlayer.isAcceptableOrUnknown(
              data['white_player']!, _whitePlayerMeta));
    } else if (isInserting) {
      context.missing(_whitePlayerMeta);
    }
    if (data.containsKey('black_player')) {
      context.handle(
          _blackPlayerMeta,
          blackPlayer.isAcceptableOrUnknown(
              data['black_player']!, _blackPlayerMeta));
    } else if (isInserting) {
      context.missing(_blackPlayerMeta);
    }
    if (data.containsKey('white_rating')) {
      context.handle(
          _whiteRatingMeta,
          whiteRating.isAcceptableOrUnknown(
              data['white_rating']!, _whiteRatingMeta));
    } else if (isInserting) {
      context.missing(_whiteRatingMeta);
    }
    if (data.containsKey('black_rating')) {
      context.handle(
          _blackRatingMeta,
          blackRating.isAcceptableOrUnknown(
              data['black_rating']!, _blackRatingMeta));
    } else if (isInserting) {
      context.missing(_blackRatingMeta);
    }
    if (data.containsKey('result')) {
      context.handle(_resultMeta,
          result.isAcceptableOrUnknown(data['result']!, _resultMeta));
    } else if (isInserting) {
      context.missing(_resultMeta);
    }
    if (data.containsKey('time_control')) {
      context.handle(
          _timeControlMeta,
          timeControl.isAcceptableOrUnknown(
              data['time_control']!, _timeControlMeta));
    } else if (isInserting) {
      context.missing(_timeControlMeta);
    }
    if (data.containsKey('time_class')) {
      context.handle(_timeClassMeta,
          timeClass.isAcceptableOrUnknown(data['time_class']!, _timeClassMeta));
    } else if (isInserting) {
      context.missing(_timeClassMeta);
    }
    if (data.containsKey('opening_name')) {
      context.handle(
          _openingNameMeta,
          openingName.isAcceptableOrUnknown(
              data['opening_name']!, _openingNameMeta));
    }
    if (data.containsKey('eco_code')) {
      context.handle(_ecoCodeMeta,
          ecoCode.isAcceptableOrUnknown(data['eco_code']!, _ecoCodeMeta));
    }
    if (data.containsKey('played_at')) {
      context.handle(_playedAtMeta,
          playedAt.isAcceptableOrUnknown(data['played_at']!, _playedAtMeta));
    } else if (isInserting) {
      context.missing(_playedAtMeta);
    }
    if (data.containsKey('pgn')) {
      context.handle(
          _pgnMeta, pgn.isAcceptableOrUnknown(data['pgn']!, _pgnMeta));
    } else if (isInserting) {
      context.missing(_pgnMeta);
    }
    if (data.containsKey('analysis_status')) {
      context.handle(
          _analysisStatusMeta,
          analysisStatus.isAcceptableOrUnknown(
              data['analysis_status']!, _analysisStatusMeta));
    }
    if (data.containsKey('white_accuracy')) {
      context.handle(
          _whiteAccuracyMeta,
          whiteAccuracy.isAcceptableOrUnknown(
              data['white_accuracy']!, _whiteAccuracyMeta));
    }
    if (data.containsKey('black_accuracy')) {
      context.handle(
          _blackAccuracyMeta,
          blackAccuracy.isAcceptableOrUnknown(
              data['black_accuracy']!, _blackAccuracyMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Game map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Game(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}id'])!,
      chesscomUrl: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}chesscom_url'])!,
      username: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}username'])!,
      userColor: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}user_color'])!,
      whitePlayer: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}white_player'])!,
      blackPlayer: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}black_player'])!,
      whiteRating: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}white_rating'])!,
      blackRating: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}black_rating'])!,
      result: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}result'])!,
      timeControl: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}time_control'])!,
      timeClass: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}time_class'])!,
      openingName: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}opening_name']),
      ecoCode: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}eco_code']),
      playedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}played_at'])!,
      pgn: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}pgn'])!,
      analysisStatus: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}analysis_status'])!,
      whiteAccuracy: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}white_accuracy']),
      blackAccuracy: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}black_accuracy']),
    );
  }

  @override
  $GamesTable createAlias(String alias) {
    return $GamesTable(attachedDatabase, alias);
  }
}

class Game extends DataClass implements Insertable<Game> {
  final int id;
  final String chesscomUrl;
  final String username;
  final String userColor;
  final String whitePlayer;
  final String blackPlayer;
  final int whiteRating;
  final int blackRating;
  final String result;
  final String timeControl;
  final String timeClass;
  final String? openingName;
  final String? ecoCode;
  final int playedAt;
  final String pgn;
  final String analysisStatus;
  final double? whiteAccuracy;
  final double? blackAccuracy;
  const Game(
      {required this.id,
      required this.chesscomUrl,
      required this.username,
      required this.userColor,
      required this.whitePlayer,
      required this.blackPlayer,
      required this.whiteRating,
      required this.blackRating,
      required this.result,
      required this.timeControl,
      required this.timeClass,
      this.openingName,
      this.ecoCode,
      required this.playedAt,
      required this.pgn,
      required this.analysisStatus,
      this.whiteAccuracy,
      this.blackAccuracy});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['chesscom_url'] = Variable<String>(chesscomUrl);
    map['username'] = Variable<String>(username);
    map['user_color'] = Variable<String>(userColor);
    map['white_player'] = Variable<String>(whitePlayer);
    map['black_player'] = Variable<String>(blackPlayer);
    map['white_rating'] = Variable<int>(whiteRating);
    map['black_rating'] = Variable<int>(blackRating);
    map['result'] = Variable<String>(result);
    map['time_control'] = Variable<String>(timeControl);
    map['time_class'] = Variable<String>(timeClass);
    if (!nullToAbsent || openingName != null) {
      map['opening_name'] = Variable<String>(openingName);
    }
    if (!nullToAbsent || ecoCode != null) {
      map['eco_code'] = Variable<String>(ecoCode);
    }
    map['played_at'] = Variable<int>(playedAt);
    map['pgn'] = Variable<String>(pgn);
    map['analysis_status'] = Variable<String>(analysisStatus);
    if (!nullToAbsent || whiteAccuracy != null) {
      map['white_accuracy'] = Variable<double>(whiteAccuracy);
    }
    if (!nullToAbsent || blackAccuracy != null) {
      map['black_accuracy'] = Variable<double>(blackAccuracy);
    }
    return map;
  }

  GamesCompanion toCompanion(bool nullToAbsent) {
    return GamesCompanion(
      id: Value(id),
      chesscomUrl: Value(chesscomUrl),
      username: Value(username),
      userColor: Value(userColor),
      whitePlayer: Value(whitePlayer),
      blackPlayer: Value(blackPlayer),
      whiteRating: Value(whiteRating),
      blackRating: Value(blackRating),
      result: Value(result),
      timeControl: Value(timeControl),
      timeClass: Value(timeClass),
      openingName: openingName == null && nullToAbsent
          ? const Value.absent()
          : Value(openingName),
      ecoCode: ecoCode == null && nullToAbsent
          ? const Value.absent()
          : Value(ecoCode),
      playedAt: Value(playedAt),
      pgn: Value(pgn),
      analysisStatus: Value(analysisStatus),
      whiteAccuracy: whiteAccuracy == null && nullToAbsent
          ? const Value.absent()
          : Value(whiteAccuracy),
      blackAccuracy: blackAccuracy == null && nullToAbsent
          ? const Value.absent()
          : Value(blackAccuracy),
    );
  }

  factory Game.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Game(
      id: serializer.fromJson<int>(json['id']),
      chesscomUrl: serializer.fromJson<String>(json['chesscomUrl']),
      username: serializer.fromJson<String>(json['username']),
      userColor: serializer.fromJson<String>(json['userColor']),
      whitePlayer: serializer.fromJson<String>(json['whitePlayer']),
      blackPlayer: serializer.fromJson<String>(json['blackPlayer']),
      whiteRating: serializer.fromJson<int>(json['whiteRating']),
      blackRating: serializer.fromJson<int>(json['blackRating']),
      result: serializer.fromJson<String>(json['result']),
      timeControl: serializer.fromJson<String>(json['timeControl']),
      timeClass: serializer.fromJson<String>(json['timeClass']),
      openingName: serializer.fromJson<String?>(json['openingName']),
      ecoCode: serializer.fromJson<String?>(json['ecoCode']),
      playedAt: serializer.fromJson<int>(json['playedAt']),
      pgn: serializer.fromJson<String>(json['pgn']),
      analysisStatus: serializer.fromJson<String>(json['analysisStatus']),
      whiteAccuracy: serializer.fromJson<double?>(json['whiteAccuracy']),
      blackAccuracy: serializer.fromJson<double?>(json['blackAccuracy']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'chesscomUrl': serializer.toJson<String>(chesscomUrl),
      'username': serializer.toJson<String>(username),
      'userColor': serializer.toJson<String>(userColor),
      'whitePlayer': serializer.toJson<String>(whitePlayer),
      'blackPlayer': serializer.toJson<String>(blackPlayer),
      'whiteRating': serializer.toJson<int>(whiteRating),
      'blackRating': serializer.toJson<int>(blackRating),
      'result': serializer.toJson<String>(result),
      'timeControl': serializer.toJson<String>(timeControl),
      'timeClass': serializer.toJson<String>(timeClass),
      'openingName': serializer.toJson<String?>(openingName),
      'ecoCode': serializer.toJson<String?>(ecoCode),
      'playedAt': serializer.toJson<int>(playedAt),
      'pgn': serializer.toJson<String>(pgn),
      'analysisStatus': serializer.toJson<String>(analysisStatus),
      'whiteAccuracy': serializer.toJson<double?>(whiteAccuracy),
      'blackAccuracy': serializer.toJson<double?>(blackAccuracy),
    };
  }

  Game copyWith(
          {int? id,
          String? chesscomUrl,
          String? username,
          String? userColor,
          String? whitePlayer,
          String? blackPlayer,
          int? whiteRating,
          int? blackRating,
          String? result,
          String? timeControl,
          String? timeClass,
          Value<String?> openingName = const Value.absent(),
          Value<String?> ecoCode = const Value.absent(),
          int? playedAt,
          String? pgn,
          String? analysisStatus,
          Value<double?> whiteAccuracy = const Value.absent(),
          Value<double?> blackAccuracy = const Value.absent()}) =>
      Game(
        id: id ?? this.id,
        chesscomUrl: chesscomUrl ?? this.chesscomUrl,
        username: username ?? this.username,
        userColor: userColor ?? this.userColor,
        whitePlayer: whitePlayer ?? this.whitePlayer,
        blackPlayer: blackPlayer ?? this.blackPlayer,
        whiteRating: whiteRating ?? this.whiteRating,
        blackRating: blackRating ?? this.blackRating,
        result: result ?? this.result,
        timeControl: timeControl ?? this.timeControl,
        timeClass: timeClass ?? this.timeClass,
        openingName: openingName.present ? openingName.value : this.openingName,
        ecoCode: ecoCode.present ? ecoCode.value : this.ecoCode,
        playedAt: playedAt ?? this.playedAt,
        pgn: pgn ?? this.pgn,
        analysisStatus: analysisStatus ?? this.analysisStatus,
        whiteAccuracy:
            whiteAccuracy.present ? whiteAccuracy.value : this.whiteAccuracy,
        blackAccuracy:
            blackAccuracy.present ? blackAccuracy.value : this.blackAccuracy,
      );
  @override
  String toString() {
    return (StringBuffer('Game(')
          ..write('id: $id, ')
          ..write('chesscomUrl: $chesscomUrl, ')
          ..write('username: $username, ')
          ..write('userColor: $userColor, ')
          ..write('whitePlayer: $whitePlayer, ')
          ..write('blackPlayer: $blackPlayer, ')
          ..write('whiteRating: $whiteRating, ')
          ..write('blackRating: $blackRating, ')
          ..write('result: $result, ')
          ..write('timeControl: $timeControl, ')
          ..write('timeClass: $timeClass, ')
          ..write('openingName: $openingName, ')
          ..write('ecoCode: $ecoCode, ')
          ..write('playedAt: $playedAt, ')
          ..write('pgn: $pgn, ')
          ..write('analysisStatus: $analysisStatus, ')
          ..write('whiteAccuracy: $whiteAccuracy, ')
          ..write('blackAccuracy: $blackAccuracy')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      id,
      chesscomUrl,
      username,
      userColor,
      whitePlayer,
      blackPlayer,
      whiteRating,
      blackRating,
      result,
      timeControl,
      timeClass,
      openingName,
      ecoCode,
      playedAt,
      pgn,
      analysisStatus,
      whiteAccuracy,
      blackAccuracy);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Game &&
          other.id == this.id &&
          other.chesscomUrl == this.chesscomUrl &&
          other.username == this.username &&
          other.userColor == this.userColor &&
          other.whitePlayer == this.whitePlayer &&
          other.blackPlayer == this.blackPlayer &&
          other.whiteRating == this.whiteRating &&
          other.blackRating == this.blackRating &&
          other.result == this.result &&
          other.timeControl == this.timeControl &&
          other.timeClass == this.timeClass &&
          other.openingName == this.openingName &&
          other.ecoCode == this.ecoCode &&
          other.playedAt == this.playedAt &&
          other.pgn == this.pgn &&
          other.analysisStatus == this.analysisStatus &&
          other.whiteAccuracy == this.whiteAccuracy &&
          other.blackAccuracy == this.blackAccuracy);
}

class GamesCompanion extends UpdateCompanion<Game> {
  final Value<int> id;
  final Value<String> chesscomUrl;
  final Value<String> username;
  final Value<String> userColor;
  final Value<String> whitePlayer;
  final Value<String> blackPlayer;
  final Value<int> whiteRating;
  final Value<int> blackRating;
  final Value<String> result;
  final Value<String> timeControl;
  final Value<String> timeClass;
  final Value<String?> openingName;
  final Value<String?> ecoCode;
  final Value<int> playedAt;
  final Value<String> pgn;
  final Value<String> analysisStatus;
  final Value<double?> whiteAccuracy;
  final Value<double?> blackAccuracy;
  const GamesCompanion({
    this.id = const Value.absent(),
    this.chesscomUrl = const Value.absent(),
    this.username = const Value.absent(),
    this.userColor = const Value.absent(),
    this.whitePlayer = const Value.absent(),
    this.blackPlayer = const Value.absent(),
    this.whiteRating = const Value.absent(),
    this.blackRating = const Value.absent(),
    this.result = const Value.absent(),
    this.timeControl = const Value.absent(),
    this.timeClass = const Value.absent(),
    this.openingName = const Value.absent(),
    this.ecoCode = const Value.absent(),
    this.playedAt = const Value.absent(),
    this.pgn = const Value.absent(),
    this.analysisStatus = const Value.absent(),
    this.whiteAccuracy = const Value.absent(),
    this.blackAccuracy = const Value.absent(),
  });
  GamesCompanion.insert({
    this.id = const Value.absent(),
    required String chesscomUrl,
    required String username,
    required String userColor,
    required String whitePlayer,
    required String blackPlayer,
    required int whiteRating,
    required int blackRating,
    required String result,
    required String timeControl,
    required String timeClass,
    this.openingName = const Value.absent(),
    this.ecoCode = const Value.absent(),
    required int playedAt,
    required String pgn,
    this.analysisStatus = const Value.absent(),
    this.whiteAccuracy = const Value.absent(),
    this.blackAccuracy = const Value.absent(),
  })  : chesscomUrl = Value(chesscomUrl),
        username = Value(username),
        userColor = Value(userColor),
        whitePlayer = Value(whitePlayer),
        blackPlayer = Value(blackPlayer),
        whiteRating = Value(whiteRating),
        blackRating = Value(blackRating),
        result = Value(result),
        timeControl = Value(timeControl),
        timeClass = Value(timeClass),
        playedAt = Value(playedAt),
        pgn = Value(pgn);
  static Insertable<Game> custom({
    Expression<int>? id,
    Expression<String>? chesscomUrl,
    Expression<String>? username,
    Expression<String>? userColor,
    Expression<String>? whitePlayer,
    Expression<String>? blackPlayer,
    Expression<int>? whiteRating,
    Expression<int>? blackRating,
    Expression<String>? result,
    Expression<String>? timeControl,
    Expression<String>? timeClass,
    Expression<String>? openingName,
    Expression<String>? ecoCode,
    Expression<int>? playedAt,
    Expression<String>? pgn,
    Expression<String>? analysisStatus,
    Expression<double>? whiteAccuracy,
    Expression<double>? blackAccuracy,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (chesscomUrl != null) 'chesscom_url': chesscomUrl,
      if (username != null) 'username': username,
      if (userColor != null) 'user_color': userColor,
      if (whitePlayer != null) 'white_player': whitePlayer,
      if (blackPlayer != null) 'black_player': blackPlayer,
      if (whiteRating != null) 'white_rating': whiteRating,
      if (blackRating != null) 'black_rating': blackRating,
      if (result != null) 'result': result,
      if (timeControl != null) 'time_control': timeControl,
      if (timeClass != null) 'time_class': timeClass,
      if (openingName != null) 'opening_name': openingName,
      if (ecoCode != null) 'eco_code': ecoCode,
      if (playedAt != null) 'played_at': playedAt,
      if (pgn != null) 'pgn': pgn,
      if (analysisStatus != null) 'analysis_status': analysisStatus,
      if (whiteAccuracy != null) 'white_accuracy': whiteAccuracy,
      if (blackAccuracy != null) 'black_accuracy': blackAccuracy,
    });
  }

  GamesCompanion copyWith(
      {Value<int>? id,
      Value<String>? chesscomUrl,
      Value<String>? username,
      Value<String>? userColor,
      Value<String>? whitePlayer,
      Value<String>? blackPlayer,
      Value<int>? whiteRating,
      Value<int>? blackRating,
      Value<String>? result,
      Value<String>? timeControl,
      Value<String>? timeClass,
      Value<String?>? openingName,
      Value<String?>? ecoCode,
      Value<int>? playedAt,
      Value<String>? pgn,
      Value<String>? analysisStatus,
      Value<double?>? whiteAccuracy,
      Value<double?>? blackAccuracy}) {
    return GamesCompanion(
      id: id ?? this.id,
      chesscomUrl: chesscomUrl ?? this.chesscomUrl,
      username: username ?? this.username,
      userColor: userColor ?? this.userColor,
      whitePlayer: whitePlayer ?? this.whitePlayer,
      blackPlayer: blackPlayer ?? this.blackPlayer,
      whiteRating: whiteRating ?? this.whiteRating,
      blackRating: blackRating ?? this.blackRating,
      result: result ?? this.result,
      timeControl: timeControl ?? this.timeControl,
      timeClass: timeClass ?? this.timeClass,
      openingName: openingName ?? this.openingName,
      ecoCode: ecoCode ?? this.ecoCode,
      playedAt: playedAt ?? this.playedAt,
      pgn: pgn ?? this.pgn,
      analysisStatus: analysisStatus ?? this.analysisStatus,
      whiteAccuracy: whiteAccuracy ?? this.whiteAccuracy,
      blackAccuracy: blackAccuracy ?? this.blackAccuracy,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (chesscomUrl.present) {
      map['chesscom_url'] = Variable<String>(chesscomUrl.value);
    }
    if (username.present) {
      map['username'] = Variable<String>(username.value);
    }
    if (userColor.present) {
      map['user_color'] = Variable<String>(userColor.value);
    }
    if (whitePlayer.present) {
      map['white_player'] = Variable<String>(whitePlayer.value);
    }
    if (blackPlayer.present) {
      map['black_player'] = Variable<String>(blackPlayer.value);
    }
    if (whiteRating.present) {
      map['white_rating'] = Variable<int>(whiteRating.value);
    }
    if (blackRating.present) {
      map['black_rating'] = Variable<int>(blackRating.value);
    }
    if (result.present) {
      map['result'] = Variable<String>(result.value);
    }
    if (timeControl.present) {
      map['time_control'] = Variable<String>(timeControl.value);
    }
    if (timeClass.present) {
      map['time_class'] = Variable<String>(timeClass.value);
    }
    if (openingName.present) {
      map['opening_name'] = Variable<String>(openingName.value);
    }
    if (ecoCode.present) {
      map['eco_code'] = Variable<String>(ecoCode.value);
    }
    if (playedAt.present) {
      map['played_at'] = Variable<int>(playedAt.value);
    }
    if (pgn.present) {
      map['pgn'] = Variable<String>(pgn.value);
    }
    if (analysisStatus.present) {
      map['analysis_status'] = Variable<String>(analysisStatus.value);
    }
    if (whiteAccuracy.present) {
      map['white_accuracy'] = Variable<double>(whiteAccuracy.value);
    }
    if (blackAccuracy.present) {
      map['black_accuracy'] = Variable<double>(blackAccuracy.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('GamesCompanion(')
          ..write('id: $id, ')
          ..write('chesscomUrl: $chesscomUrl, ')
          ..write('username: $username, ')
          ..write('userColor: $userColor, ')
          ..write('whitePlayer: $whitePlayer, ')
          ..write('blackPlayer: $blackPlayer, ')
          ..write('whiteRating: $whiteRating, ')
          ..write('blackRating: $blackRating, ')
          ..write('result: $result, ')
          ..write('timeControl: $timeControl, ')
          ..write('timeClass: $timeClass, ')
          ..write('openingName: $openingName, ')
          ..write('ecoCode: $ecoCode, ')
          ..write('playedAt: $playedAt, ')
          ..write('pgn: $pgn, ')
          ..write('analysisStatus: $analysisStatus, ')
          ..write('whiteAccuracy: $whiteAccuracy, ')
          ..write('blackAccuracy: $blackAccuracy')
          ..write(')'))
        .toString();
  }
}

class $MovesTable extends Moves with TableInfo<$MovesTable, Move> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MovesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
      'id', aliasedName, false,
      hasAutoIncrement: true,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultConstraints:
          GeneratedColumn.constraintIsAlways('PRIMARY KEY AUTOINCREMENT'));
  static const VerificationMeta _gameIdMeta = const VerificationMeta('gameId');
  @override
  late final GeneratedColumn<int> gameId = GeneratedColumn<int>(
      'game_id', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: true,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES games (id) ON DELETE CASCADE'));
  static const VerificationMeta _plyMeta = const VerificationMeta('ply');
  @override
  late final GeneratedColumn<int> ply = GeneratedColumn<int>(
      'ply', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _fenBeforeMeta =
      const VerificationMeta('fenBefore');
  @override
  late final GeneratedColumn<String> fenBefore = GeneratedColumn<String>(
      'fen_before', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _fenAfterMeta =
      const VerificationMeta('fenAfter');
  @override
  late final GeneratedColumn<String> fenAfter = GeneratedColumn<String>(
      'fen_after', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _uciMoveMeta =
      const VerificationMeta('uciMove');
  @override
  late final GeneratedColumn<String> uciMove = GeneratedColumn<String>(
      'uci_move', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _sanMoveMeta =
      const VerificationMeta('sanMove');
  @override
  late final GeneratedColumn<String> sanMove = GeneratedColumn<String>(
      'san_move', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _bestMoveUciMeta =
      const VerificationMeta('bestMoveUci');
  @override
  late final GeneratedColumn<String> bestMoveUci = GeneratedColumn<String>(
      'best_move_uci', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _bestMoveSanMeta =
      const VerificationMeta('bestMoveSan');
  @override
  late final GeneratedColumn<String> bestMoveSan = GeneratedColumn<String>(
      'best_move_san', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _cpEvalBeforeMeta =
      const VerificationMeta('cpEvalBefore');
  @override
  late final GeneratedColumn<int> cpEvalBefore = GeneratedColumn<int>(
      'cp_eval_before', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _mateEvalBeforeMeta =
      const VerificationMeta('mateEvalBefore');
  @override
  late final GeneratedColumn<int> mateEvalBefore = GeneratedColumn<int>(
      'mate_eval_before', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _cpEvalAfterMeta =
      const VerificationMeta('cpEvalAfter');
  @override
  late final GeneratedColumn<int> cpEvalAfter = GeneratedColumn<int>(
      'cp_eval_after', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _mateEvalAfterMeta =
      const VerificationMeta('mateEvalAfter');
  @override
  late final GeneratedColumn<int> mateEvalAfter = GeneratedColumn<int>(
      'mate_eval_after', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _secondBestCpMeta =
      const VerificationMeta('secondBestCp');
  @override
  late final GeneratedColumn<int> secondBestCp = GeneratedColumn<int>(
      'second_best_cp', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _secondBestMateMeta =
      const VerificationMeta('secondBestMate');
  @override
  late final GeneratedColumn<int> secondBestMate = GeneratedColumn<int>(
      'second_best_mate', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  static const VerificationMeta _bestPvUciMeta =
      const VerificationMeta('bestPvUci');
  @override
  late final GeneratedColumn<String> bestPvUci = GeneratedColumn<String>(
      'best_pv_uci', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _refutationPvUciMeta =
      const VerificationMeta('refutationPvUci');
  @override
  late final GeneratedColumn<String> refutationPvUci = GeneratedColumn<String>(
      'refutation_pv_uci', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  static const VerificationMeta _winPctDropMeta =
      const VerificationMeta('winPctDrop');
  @override
  late final GeneratedColumn<double> winPctDrop = GeneratedColumn<double>(
      'win_pct_drop', aliasedName, false,
      type: DriftSqlType.double, requiredDuringInsert: true);
  static const VerificationMeta _moveAccuracyMeta =
      const VerificationMeta('moveAccuracy');
  @override
  late final GeneratedColumn<double> moveAccuracy = GeneratedColumn<double>(
      'move_accuracy', aliasedName, false,
      type: DriftSqlType.double, requiredDuringInsert: true);
  static const VerificationMeta _classificationMeta =
      const VerificationMeta('classification');
  @override
  late final GeneratedColumn<String> classification = GeneratedColumn<String>(
      'classification', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _motifFactsJsonMeta =
      const VerificationMeta('motifFactsJson');
  @override
  late final GeneratedColumn<String> motifFactsJson = GeneratedColumn<String>(
      'motif_facts_json', aliasedName, true,
      type: DriftSqlType.string, requiredDuringInsert: false);
  @override
  List<GeneratedColumn> get $columns => [
        id,
        gameId,
        ply,
        fenBefore,
        fenAfter,
        uciMove,
        sanMove,
        bestMoveUci,
        bestMoveSan,
        cpEvalBefore,
        mateEvalBefore,
        cpEvalAfter,
        mateEvalAfter,
        secondBestCp,
        secondBestMate,
        bestPvUci,
        refutationPvUci,
        winPctDrop,
        moveAccuracy,
        classification,
        motifFactsJson
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'moves';
  @override
  VerificationContext validateIntegrity(Insertable<Move> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('game_id')) {
      context.handle(_gameIdMeta,
          gameId.isAcceptableOrUnknown(data['game_id']!, _gameIdMeta));
    } else if (isInserting) {
      context.missing(_gameIdMeta);
    }
    if (data.containsKey('ply')) {
      context.handle(
          _plyMeta, ply.isAcceptableOrUnknown(data['ply']!, _plyMeta));
    } else if (isInserting) {
      context.missing(_plyMeta);
    }
    if (data.containsKey('fen_before')) {
      context.handle(_fenBeforeMeta,
          fenBefore.isAcceptableOrUnknown(data['fen_before']!, _fenBeforeMeta));
    } else if (isInserting) {
      context.missing(_fenBeforeMeta);
    }
    if (data.containsKey('fen_after')) {
      context.handle(_fenAfterMeta,
          fenAfter.isAcceptableOrUnknown(data['fen_after']!, _fenAfterMeta));
    } else if (isInserting) {
      context.missing(_fenAfterMeta);
    }
    if (data.containsKey('uci_move')) {
      context.handle(_uciMoveMeta,
          uciMove.isAcceptableOrUnknown(data['uci_move']!, _uciMoveMeta));
    } else if (isInserting) {
      context.missing(_uciMoveMeta);
    }
    if (data.containsKey('san_move')) {
      context.handle(_sanMoveMeta,
          sanMove.isAcceptableOrUnknown(data['san_move']!, _sanMoveMeta));
    } else if (isInserting) {
      context.missing(_sanMoveMeta);
    }
    if (data.containsKey('best_move_uci')) {
      context.handle(
          _bestMoveUciMeta,
          bestMoveUci.isAcceptableOrUnknown(
              data['best_move_uci']!, _bestMoveUciMeta));
    }
    if (data.containsKey('best_move_san')) {
      context.handle(
          _bestMoveSanMeta,
          bestMoveSan.isAcceptableOrUnknown(
              data['best_move_san']!, _bestMoveSanMeta));
    }
    if (data.containsKey('cp_eval_before')) {
      context.handle(
          _cpEvalBeforeMeta,
          cpEvalBefore.isAcceptableOrUnknown(
              data['cp_eval_before']!, _cpEvalBeforeMeta));
    }
    if (data.containsKey('mate_eval_before')) {
      context.handle(
          _mateEvalBeforeMeta,
          mateEvalBefore.isAcceptableOrUnknown(
              data['mate_eval_before']!, _mateEvalBeforeMeta));
    }
    if (data.containsKey('cp_eval_after')) {
      context.handle(
          _cpEvalAfterMeta,
          cpEvalAfter.isAcceptableOrUnknown(
              data['cp_eval_after']!, _cpEvalAfterMeta));
    }
    if (data.containsKey('mate_eval_after')) {
      context.handle(
          _mateEvalAfterMeta,
          mateEvalAfter.isAcceptableOrUnknown(
              data['mate_eval_after']!, _mateEvalAfterMeta));
    }
    if (data.containsKey('second_best_cp')) {
      context.handle(
          _secondBestCpMeta,
          secondBestCp.isAcceptableOrUnknown(
              data['second_best_cp']!, _secondBestCpMeta));
    }
    if (data.containsKey('second_best_mate')) {
      context.handle(
          _secondBestMateMeta,
          secondBestMate.isAcceptableOrUnknown(
              data['second_best_mate']!, _secondBestMateMeta));
    }
    if (data.containsKey('best_pv_uci')) {
      context.handle(
          _bestPvUciMeta,
          bestPvUci.isAcceptableOrUnknown(
              data['best_pv_uci']!, _bestPvUciMeta));
    }
    if (data.containsKey('refutation_pv_uci')) {
      context.handle(
          _refutationPvUciMeta,
          refutationPvUci.isAcceptableOrUnknown(
              data['refutation_pv_uci']!, _refutationPvUciMeta));
    }
    if (data.containsKey('win_pct_drop')) {
      context.handle(
          _winPctDropMeta,
          winPctDrop.isAcceptableOrUnknown(
              data['win_pct_drop']!, _winPctDropMeta));
    } else if (isInserting) {
      context.missing(_winPctDropMeta);
    }
    if (data.containsKey('move_accuracy')) {
      context.handle(
          _moveAccuracyMeta,
          moveAccuracy.isAcceptableOrUnknown(
              data['move_accuracy']!, _moveAccuracyMeta));
    } else if (isInserting) {
      context.missing(_moveAccuracyMeta);
    }
    if (data.containsKey('classification')) {
      context.handle(
          _classificationMeta,
          classification.isAcceptableOrUnknown(
              data['classification']!, _classificationMeta));
    } else if (isInserting) {
      context.missing(_classificationMeta);
    }
    if (data.containsKey('motif_facts_json')) {
      context.handle(
          _motifFactsJsonMeta,
          motifFactsJson.isAcceptableOrUnknown(
              data['motif_facts_json']!, _motifFactsJsonMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Move map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Move(
      id: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}id'])!,
      gameId: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}game_id'])!,
      ply: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}ply'])!,
      fenBefore: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}fen_before'])!,
      fenAfter: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}fen_after'])!,
      uciMove: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}uci_move'])!,
      sanMove: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}san_move'])!,
      bestMoveUci: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}best_move_uci']),
      bestMoveSan: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}best_move_san']),
      cpEvalBefore: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}cp_eval_before']),
      mateEvalBefore: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}mate_eval_before']),
      cpEvalAfter: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}cp_eval_after']),
      mateEvalAfter: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}mate_eval_after']),
      secondBestCp: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}second_best_cp']),
      secondBestMate: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}second_best_mate']),
      bestPvUci: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}best_pv_uci']),
      refutationPvUci: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}refutation_pv_uci']),
      winPctDrop: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}win_pct_drop'])!,
      moveAccuracy: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}move_accuracy'])!,
      classification: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}classification'])!,
      motifFactsJson: attachedDatabase.typeMapping.read(
          DriftSqlType.string, data['${effectivePrefix}motif_facts_json']),
    );
  }

  @override
  $MovesTable createAlias(String alias) {
    return $MovesTable(attachedDatabase, alias);
  }
}

class Move extends DataClass implements Insertable<Move> {
  final int id;
  final int gameId;
  final int ply;
  final String fenBefore;
  final String fenAfter;
  final String uciMove;
  final String sanMove;
  final String? bestMoveUci;
  final String? bestMoveSan;
  final int? cpEvalBefore;
  final int? mateEvalBefore;
  final int? cpEvalAfter;
  final int? mateEvalAfter;
  final int? secondBestCp;
  final int? secondBestMate;
  final String? bestPvUci;
  final String? refutationPvUci;
  final double winPctDrop;
  final double moveAccuracy;
  final String classification;
  final String? motifFactsJson;
  const Move(
      {required this.id,
      required this.gameId,
      required this.ply,
      required this.fenBefore,
      required this.fenAfter,
      required this.uciMove,
      required this.sanMove,
      this.bestMoveUci,
      this.bestMoveSan,
      this.cpEvalBefore,
      this.mateEvalBefore,
      this.cpEvalAfter,
      this.mateEvalAfter,
      this.secondBestCp,
      this.secondBestMate,
      this.bestPvUci,
      this.refutationPvUci,
      required this.winPctDrop,
      required this.moveAccuracy,
      required this.classification,
      this.motifFactsJson});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['game_id'] = Variable<int>(gameId);
    map['ply'] = Variable<int>(ply);
    map['fen_before'] = Variable<String>(fenBefore);
    map['fen_after'] = Variable<String>(fenAfter);
    map['uci_move'] = Variable<String>(uciMove);
    map['san_move'] = Variable<String>(sanMove);
    if (!nullToAbsent || bestMoveUci != null) {
      map['best_move_uci'] = Variable<String>(bestMoveUci);
    }
    if (!nullToAbsent || bestMoveSan != null) {
      map['best_move_san'] = Variable<String>(bestMoveSan);
    }
    if (!nullToAbsent || cpEvalBefore != null) {
      map['cp_eval_before'] = Variable<int>(cpEvalBefore);
    }
    if (!nullToAbsent || mateEvalBefore != null) {
      map['mate_eval_before'] = Variable<int>(mateEvalBefore);
    }
    if (!nullToAbsent || cpEvalAfter != null) {
      map['cp_eval_after'] = Variable<int>(cpEvalAfter);
    }
    if (!nullToAbsent || mateEvalAfter != null) {
      map['mate_eval_after'] = Variable<int>(mateEvalAfter);
    }
    if (!nullToAbsent || secondBestCp != null) {
      map['second_best_cp'] = Variable<int>(secondBestCp);
    }
    if (!nullToAbsent || secondBestMate != null) {
      map['second_best_mate'] = Variable<int>(secondBestMate);
    }
    if (!nullToAbsent || bestPvUci != null) {
      map['best_pv_uci'] = Variable<String>(bestPvUci);
    }
    if (!nullToAbsent || refutationPvUci != null) {
      map['refutation_pv_uci'] = Variable<String>(refutationPvUci);
    }
    map['win_pct_drop'] = Variable<double>(winPctDrop);
    map['move_accuracy'] = Variable<double>(moveAccuracy);
    map['classification'] = Variable<String>(classification);
    if (!nullToAbsent || motifFactsJson != null) {
      map['motif_facts_json'] = Variable<String>(motifFactsJson);
    }
    return map;
  }

  MovesCompanion toCompanion(bool nullToAbsent) {
    return MovesCompanion(
      id: Value(id),
      gameId: Value(gameId),
      ply: Value(ply),
      fenBefore: Value(fenBefore),
      fenAfter: Value(fenAfter),
      uciMove: Value(uciMove),
      sanMove: Value(sanMove),
      bestMoveUci: bestMoveUci == null && nullToAbsent
          ? const Value.absent()
          : Value(bestMoveUci),
      bestMoveSan: bestMoveSan == null && nullToAbsent
          ? const Value.absent()
          : Value(bestMoveSan),
      cpEvalBefore: cpEvalBefore == null && nullToAbsent
          ? const Value.absent()
          : Value(cpEvalBefore),
      mateEvalBefore: mateEvalBefore == null && nullToAbsent
          ? const Value.absent()
          : Value(mateEvalBefore),
      cpEvalAfter: cpEvalAfter == null && nullToAbsent
          ? const Value.absent()
          : Value(cpEvalAfter),
      mateEvalAfter: mateEvalAfter == null && nullToAbsent
          ? const Value.absent()
          : Value(mateEvalAfter),
      secondBestCp: secondBestCp == null && nullToAbsent
          ? const Value.absent()
          : Value(secondBestCp),
      secondBestMate: secondBestMate == null && nullToAbsent
          ? const Value.absent()
          : Value(secondBestMate),
      bestPvUci: bestPvUci == null && nullToAbsent
          ? const Value.absent()
          : Value(bestPvUci),
      refutationPvUci: refutationPvUci == null && nullToAbsent
          ? const Value.absent()
          : Value(refutationPvUci),
      winPctDrop: Value(winPctDrop),
      moveAccuracy: Value(moveAccuracy),
      classification: Value(classification),
      motifFactsJson: motifFactsJson == null && nullToAbsent
          ? const Value.absent()
          : Value(motifFactsJson),
    );
  }

  factory Move.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Move(
      id: serializer.fromJson<int>(json['id']),
      gameId: serializer.fromJson<int>(json['gameId']),
      ply: serializer.fromJson<int>(json['ply']),
      fenBefore: serializer.fromJson<String>(json['fenBefore']),
      fenAfter: serializer.fromJson<String>(json['fenAfter']),
      uciMove: serializer.fromJson<String>(json['uciMove']),
      sanMove: serializer.fromJson<String>(json['sanMove']),
      bestMoveUci: serializer.fromJson<String?>(json['bestMoveUci']),
      bestMoveSan: serializer.fromJson<String?>(json['bestMoveSan']),
      cpEvalBefore: serializer.fromJson<int?>(json['cpEvalBefore']),
      mateEvalBefore: serializer.fromJson<int?>(json['mateEvalBefore']),
      cpEvalAfter: serializer.fromJson<int?>(json['cpEvalAfter']),
      mateEvalAfter: serializer.fromJson<int?>(json['mateEvalAfter']),
      secondBestCp: serializer.fromJson<int?>(json['secondBestCp']),
      secondBestMate: serializer.fromJson<int?>(json['secondBestMate']),
      bestPvUci: serializer.fromJson<String?>(json['bestPvUci']),
      refutationPvUci: serializer.fromJson<String?>(json['refutationPvUci']),
      winPctDrop: serializer.fromJson<double>(json['winPctDrop']),
      moveAccuracy: serializer.fromJson<double>(json['moveAccuracy']),
      classification: serializer.fromJson<String>(json['classification']),
      motifFactsJson: serializer.fromJson<String?>(json['motifFactsJson']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'gameId': serializer.toJson<int>(gameId),
      'ply': serializer.toJson<int>(ply),
      'fenBefore': serializer.toJson<String>(fenBefore),
      'fenAfter': serializer.toJson<String>(fenAfter),
      'uciMove': serializer.toJson<String>(uciMove),
      'sanMove': serializer.toJson<String>(sanMove),
      'bestMoveUci': serializer.toJson<String?>(bestMoveUci),
      'bestMoveSan': serializer.toJson<String?>(bestMoveSan),
      'cpEvalBefore': serializer.toJson<int?>(cpEvalBefore),
      'mateEvalBefore': serializer.toJson<int?>(mateEvalBefore),
      'cpEvalAfter': serializer.toJson<int?>(cpEvalAfter),
      'mateEvalAfter': serializer.toJson<int?>(mateEvalAfter),
      'secondBestCp': serializer.toJson<int?>(secondBestCp),
      'secondBestMate': serializer.toJson<int?>(secondBestMate),
      'bestPvUci': serializer.toJson<String?>(bestPvUci),
      'refutationPvUci': serializer.toJson<String?>(refutationPvUci),
      'winPctDrop': serializer.toJson<double>(winPctDrop),
      'moveAccuracy': serializer.toJson<double>(moveAccuracy),
      'classification': serializer.toJson<String>(classification),
      'motifFactsJson': serializer.toJson<String?>(motifFactsJson),
    };
  }

  Move copyWith(
          {int? id,
          int? gameId,
          int? ply,
          String? fenBefore,
          String? fenAfter,
          String? uciMove,
          String? sanMove,
          Value<String?> bestMoveUci = const Value.absent(),
          Value<String?> bestMoveSan = const Value.absent(),
          Value<int?> cpEvalBefore = const Value.absent(),
          Value<int?> mateEvalBefore = const Value.absent(),
          Value<int?> cpEvalAfter = const Value.absent(),
          Value<int?> mateEvalAfter = const Value.absent(),
          Value<int?> secondBestCp = const Value.absent(),
          Value<int?> secondBestMate = const Value.absent(),
          Value<String?> bestPvUci = const Value.absent(),
          Value<String?> refutationPvUci = const Value.absent(),
          double? winPctDrop,
          double? moveAccuracy,
          String? classification,
          Value<String?> motifFactsJson = const Value.absent()}) =>
      Move(
        id: id ?? this.id,
        gameId: gameId ?? this.gameId,
        ply: ply ?? this.ply,
        fenBefore: fenBefore ?? this.fenBefore,
        fenAfter: fenAfter ?? this.fenAfter,
        uciMove: uciMove ?? this.uciMove,
        sanMove: sanMove ?? this.sanMove,
        bestMoveUci: bestMoveUci.present ? bestMoveUci.value : this.bestMoveUci,
        bestMoveSan: bestMoveSan.present ? bestMoveSan.value : this.bestMoveSan,
        cpEvalBefore:
            cpEvalBefore.present ? cpEvalBefore.value : this.cpEvalBefore,
        mateEvalBefore:
            mateEvalBefore.present ? mateEvalBefore.value : this.mateEvalBefore,
        cpEvalAfter: cpEvalAfter.present ? cpEvalAfter.value : this.cpEvalAfter,
        mateEvalAfter:
            mateEvalAfter.present ? mateEvalAfter.value : this.mateEvalAfter,
        secondBestCp:
            secondBestCp.present ? secondBestCp.value : this.secondBestCp,
        secondBestMate:
            secondBestMate.present ? secondBestMate.value : this.secondBestMate,
        bestPvUci: bestPvUci.present ? bestPvUci.value : this.bestPvUci,
        refutationPvUci: refutationPvUci.present
            ? refutationPvUci.value
            : this.refutationPvUci,
        winPctDrop: winPctDrop ?? this.winPctDrop,
        moveAccuracy: moveAccuracy ?? this.moveAccuracy,
        classification: classification ?? this.classification,
        motifFactsJson:
            motifFactsJson.present ? motifFactsJson.value : this.motifFactsJson,
      );
  @override
  String toString() {
    return (StringBuffer('Move(')
          ..write('id: $id, ')
          ..write('gameId: $gameId, ')
          ..write('ply: $ply, ')
          ..write('fenBefore: $fenBefore, ')
          ..write('fenAfter: $fenAfter, ')
          ..write('uciMove: $uciMove, ')
          ..write('sanMove: $sanMove, ')
          ..write('bestMoveUci: $bestMoveUci, ')
          ..write('bestMoveSan: $bestMoveSan, ')
          ..write('cpEvalBefore: $cpEvalBefore, ')
          ..write('mateEvalBefore: $mateEvalBefore, ')
          ..write('cpEvalAfter: $cpEvalAfter, ')
          ..write('mateEvalAfter: $mateEvalAfter, ')
          ..write('secondBestCp: $secondBestCp, ')
          ..write('secondBestMate: $secondBestMate, ')
          ..write('bestPvUci: $bestPvUci, ')
          ..write('refutationPvUci: $refutationPvUci, ')
          ..write('winPctDrop: $winPctDrop, ')
          ..write('moveAccuracy: $moveAccuracy, ')
          ..write('classification: $classification, ')
          ..write('motifFactsJson: $motifFactsJson')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hashAll([
        id,
        gameId,
        ply,
        fenBefore,
        fenAfter,
        uciMove,
        sanMove,
        bestMoveUci,
        bestMoveSan,
        cpEvalBefore,
        mateEvalBefore,
        cpEvalAfter,
        mateEvalAfter,
        secondBestCp,
        secondBestMate,
        bestPvUci,
        refutationPvUci,
        winPctDrop,
        moveAccuracy,
        classification,
        motifFactsJson
      ]);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Move &&
          other.id == this.id &&
          other.gameId == this.gameId &&
          other.ply == this.ply &&
          other.fenBefore == this.fenBefore &&
          other.fenAfter == this.fenAfter &&
          other.uciMove == this.uciMove &&
          other.sanMove == this.sanMove &&
          other.bestMoveUci == this.bestMoveUci &&
          other.bestMoveSan == this.bestMoveSan &&
          other.cpEvalBefore == this.cpEvalBefore &&
          other.mateEvalBefore == this.mateEvalBefore &&
          other.cpEvalAfter == this.cpEvalAfter &&
          other.mateEvalAfter == this.mateEvalAfter &&
          other.secondBestCp == this.secondBestCp &&
          other.secondBestMate == this.secondBestMate &&
          other.bestPvUci == this.bestPvUci &&
          other.refutationPvUci == this.refutationPvUci &&
          other.winPctDrop == this.winPctDrop &&
          other.moveAccuracy == this.moveAccuracy &&
          other.classification == this.classification &&
          other.motifFactsJson == this.motifFactsJson);
}

class MovesCompanion extends UpdateCompanion<Move> {
  final Value<int> id;
  final Value<int> gameId;
  final Value<int> ply;
  final Value<String> fenBefore;
  final Value<String> fenAfter;
  final Value<String> uciMove;
  final Value<String> sanMove;
  final Value<String?> bestMoveUci;
  final Value<String?> bestMoveSan;
  final Value<int?> cpEvalBefore;
  final Value<int?> mateEvalBefore;
  final Value<int?> cpEvalAfter;
  final Value<int?> mateEvalAfter;
  final Value<int?> secondBestCp;
  final Value<int?> secondBestMate;
  final Value<String?> bestPvUci;
  final Value<String?> refutationPvUci;
  final Value<double> winPctDrop;
  final Value<double> moveAccuracy;
  final Value<String> classification;
  final Value<String?> motifFactsJson;
  const MovesCompanion({
    this.id = const Value.absent(),
    this.gameId = const Value.absent(),
    this.ply = const Value.absent(),
    this.fenBefore = const Value.absent(),
    this.fenAfter = const Value.absent(),
    this.uciMove = const Value.absent(),
    this.sanMove = const Value.absent(),
    this.bestMoveUci = const Value.absent(),
    this.bestMoveSan = const Value.absent(),
    this.cpEvalBefore = const Value.absent(),
    this.mateEvalBefore = const Value.absent(),
    this.cpEvalAfter = const Value.absent(),
    this.mateEvalAfter = const Value.absent(),
    this.secondBestCp = const Value.absent(),
    this.secondBestMate = const Value.absent(),
    this.bestPvUci = const Value.absent(),
    this.refutationPvUci = const Value.absent(),
    this.winPctDrop = const Value.absent(),
    this.moveAccuracy = const Value.absent(),
    this.classification = const Value.absent(),
    this.motifFactsJson = const Value.absent(),
  });
  MovesCompanion.insert({
    this.id = const Value.absent(),
    required int gameId,
    required int ply,
    required String fenBefore,
    required String fenAfter,
    required String uciMove,
    required String sanMove,
    this.bestMoveUci = const Value.absent(),
    this.bestMoveSan = const Value.absent(),
    this.cpEvalBefore = const Value.absent(),
    this.mateEvalBefore = const Value.absent(),
    this.cpEvalAfter = const Value.absent(),
    this.mateEvalAfter = const Value.absent(),
    this.secondBestCp = const Value.absent(),
    this.secondBestMate = const Value.absent(),
    this.bestPvUci = const Value.absent(),
    this.refutationPvUci = const Value.absent(),
    required double winPctDrop,
    required double moveAccuracy,
    required String classification,
    this.motifFactsJson = const Value.absent(),
  })  : gameId = Value(gameId),
        ply = Value(ply),
        fenBefore = Value(fenBefore),
        fenAfter = Value(fenAfter),
        uciMove = Value(uciMove),
        sanMove = Value(sanMove),
        winPctDrop = Value(winPctDrop),
        moveAccuracy = Value(moveAccuracy),
        classification = Value(classification);
  static Insertable<Move> custom({
    Expression<int>? id,
    Expression<int>? gameId,
    Expression<int>? ply,
    Expression<String>? fenBefore,
    Expression<String>? fenAfter,
    Expression<String>? uciMove,
    Expression<String>? sanMove,
    Expression<String>? bestMoveUci,
    Expression<String>? bestMoveSan,
    Expression<int>? cpEvalBefore,
    Expression<int>? mateEvalBefore,
    Expression<int>? cpEvalAfter,
    Expression<int>? mateEvalAfter,
    Expression<int>? secondBestCp,
    Expression<int>? secondBestMate,
    Expression<String>? bestPvUci,
    Expression<String>? refutationPvUci,
    Expression<double>? winPctDrop,
    Expression<double>? moveAccuracy,
    Expression<String>? classification,
    Expression<String>? motifFactsJson,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (gameId != null) 'game_id': gameId,
      if (ply != null) 'ply': ply,
      if (fenBefore != null) 'fen_before': fenBefore,
      if (fenAfter != null) 'fen_after': fenAfter,
      if (uciMove != null) 'uci_move': uciMove,
      if (sanMove != null) 'san_move': sanMove,
      if (bestMoveUci != null) 'best_move_uci': bestMoveUci,
      if (bestMoveSan != null) 'best_move_san': bestMoveSan,
      if (cpEvalBefore != null) 'cp_eval_before': cpEvalBefore,
      if (mateEvalBefore != null) 'mate_eval_before': mateEvalBefore,
      if (cpEvalAfter != null) 'cp_eval_after': cpEvalAfter,
      if (mateEvalAfter != null) 'mate_eval_after': mateEvalAfter,
      if (secondBestCp != null) 'second_best_cp': secondBestCp,
      if (secondBestMate != null) 'second_best_mate': secondBestMate,
      if (bestPvUci != null) 'best_pv_uci': bestPvUci,
      if (refutationPvUci != null) 'refutation_pv_uci': refutationPvUci,
      if (winPctDrop != null) 'win_pct_drop': winPctDrop,
      if (moveAccuracy != null) 'move_accuracy': moveAccuracy,
      if (classification != null) 'classification': classification,
      if (motifFactsJson != null) 'motif_facts_json': motifFactsJson,
    });
  }

  MovesCompanion copyWith(
      {Value<int>? id,
      Value<int>? gameId,
      Value<int>? ply,
      Value<String>? fenBefore,
      Value<String>? fenAfter,
      Value<String>? uciMove,
      Value<String>? sanMove,
      Value<String?>? bestMoveUci,
      Value<String?>? bestMoveSan,
      Value<int?>? cpEvalBefore,
      Value<int?>? mateEvalBefore,
      Value<int?>? cpEvalAfter,
      Value<int?>? mateEvalAfter,
      Value<int?>? secondBestCp,
      Value<int?>? secondBestMate,
      Value<String?>? bestPvUci,
      Value<String?>? refutationPvUci,
      Value<double>? winPctDrop,
      Value<double>? moveAccuracy,
      Value<String>? classification,
      Value<String?>? motifFactsJson}) {
    return MovesCompanion(
      id: id ?? this.id,
      gameId: gameId ?? this.gameId,
      ply: ply ?? this.ply,
      fenBefore: fenBefore ?? this.fenBefore,
      fenAfter: fenAfter ?? this.fenAfter,
      uciMove: uciMove ?? this.uciMove,
      sanMove: sanMove ?? this.sanMove,
      bestMoveUci: bestMoveUci ?? this.bestMoveUci,
      bestMoveSan: bestMoveSan ?? this.bestMoveSan,
      cpEvalBefore: cpEvalBefore ?? this.cpEvalBefore,
      mateEvalBefore: mateEvalBefore ?? this.mateEvalBefore,
      cpEvalAfter: cpEvalAfter ?? this.cpEvalAfter,
      mateEvalAfter: mateEvalAfter ?? this.mateEvalAfter,
      secondBestCp: secondBestCp ?? this.secondBestCp,
      secondBestMate: secondBestMate ?? this.secondBestMate,
      bestPvUci: bestPvUci ?? this.bestPvUci,
      refutationPvUci: refutationPvUci ?? this.refutationPvUci,
      winPctDrop: winPctDrop ?? this.winPctDrop,
      moveAccuracy: moveAccuracy ?? this.moveAccuracy,
      classification: classification ?? this.classification,
      motifFactsJson: motifFactsJson ?? this.motifFactsJson,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (gameId.present) {
      map['game_id'] = Variable<int>(gameId.value);
    }
    if (ply.present) {
      map['ply'] = Variable<int>(ply.value);
    }
    if (fenBefore.present) {
      map['fen_before'] = Variable<String>(fenBefore.value);
    }
    if (fenAfter.present) {
      map['fen_after'] = Variable<String>(fenAfter.value);
    }
    if (uciMove.present) {
      map['uci_move'] = Variable<String>(uciMove.value);
    }
    if (sanMove.present) {
      map['san_move'] = Variable<String>(sanMove.value);
    }
    if (bestMoveUci.present) {
      map['best_move_uci'] = Variable<String>(bestMoveUci.value);
    }
    if (bestMoveSan.present) {
      map['best_move_san'] = Variable<String>(bestMoveSan.value);
    }
    if (cpEvalBefore.present) {
      map['cp_eval_before'] = Variable<int>(cpEvalBefore.value);
    }
    if (mateEvalBefore.present) {
      map['mate_eval_before'] = Variable<int>(mateEvalBefore.value);
    }
    if (cpEvalAfter.present) {
      map['cp_eval_after'] = Variable<int>(cpEvalAfter.value);
    }
    if (mateEvalAfter.present) {
      map['mate_eval_after'] = Variable<int>(mateEvalAfter.value);
    }
    if (secondBestCp.present) {
      map['second_best_cp'] = Variable<int>(secondBestCp.value);
    }
    if (secondBestMate.present) {
      map['second_best_mate'] = Variable<int>(secondBestMate.value);
    }
    if (bestPvUci.present) {
      map['best_pv_uci'] = Variable<String>(bestPvUci.value);
    }
    if (refutationPvUci.present) {
      map['refutation_pv_uci'] = Variable<String>(refutationPvUci.value);
    }
    if (winPctDrop.present) {
      map['win_pct_drop'] = Variable<double>(winPctDrop.value);
    }
    if (moveAccuracy.present) {
      map['move_accuracy'] = Variable<double>(moveAccuracy.value);
    }
    if (classification.present) {
      map['classification'] = Variable<String>(classification.value);
    }
    if (motifFactsJson.present) {
      map['motif_facts_json'] = Variable<String>(motifFactsJson.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MovesCompanion(')
          ..write('id: $id, ')
          ..write('gameId: $gameId, ')
          ..write('ply: $ply, ')
          ..write('fenBefore: $fenBefore, ')
          ..write('fenAfter: $fenAfter, ')
          ..write('uciMove: $uciMove, ')
          ..write('sanMove: $sanMove, ')
          ..write('bestMoveUci: $bestMoveUci, ')
          ..write('bestMoveSan: $bestMoveSan, ')
          ..write('cpEvalBefore: $cpEvalBefore, ')
          ..write('mateEvalBefore: $mateEvalBefore, ')
          ..write('cpEvalAfter: $cpEvalAfter, ')
          ..write('mateEvalAfter: $mateEvalAfter, ')
          ..write('secondBestCp: $secondBestCp, ')
          ..write('secondBestMate: $secondBestMate, ')
          ..write('bestPvUci: $bestPvUci, ')
          ..write('refutationPvUci: $refutationPvUci, ')
          ..write('winPctDrop: $winPctDrop, ')
          ..write('moveAccuracy: $moveAccuracy, ')
          ..write('classification: $classification, ')
          ..write('motifFactsJson: $motifFactsJson')
          ..write(')'))
        .toString();
  }
}

class $AppSettingsTable extends AppSettings
    with TableInfo<$AppSettingsTable, AppSetting> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AppSettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
      'key', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
      'value', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'app_settings';
  @override
  VerificationContext validateIntegrity(Insertable<AppSetting> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
          _keyMeta, key.isAcceptableOrUnknown(data['key']!, _keyMeta));
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
          _valueMeta, value.isAcceptableOrUnknown(data['value']!, _valueMeta));
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  AppSetting map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AppSetting(
      key: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}key'])!,
      value: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}value'])!,
    );
  }

  @override
  $AppSettingsTable createAlias(String alias) {
    return $AppSettingsTable(attachedDatabase, alias);
  }
}

class AppSetting extends DataClass implements Insertable<AppSetting> {
  final String key;
  final String value;
  const AppSetting({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  AppSettingsCompanion toCompanion(bool nullToAbsent) {
    return AppSettingsCompanion(
      key: Value(key),
      value: Value(value),
    );
  }

  factory AppSetting.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AppSetting(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  AppSetting copyWith({String? key, String? value}) => AppSetting(
        key: key ?? this.key,
        value: value ?? this.value,
      );
  @override
  String toString() {
    return (StringBuffer('AppSetting(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AppSetting &&
          other.key == this.key &&
          other.value == this.value);
}

class AppSettingsCompanion extends UpdateCompanion<AppSetting> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const AppSettingsCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AppSettingsCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  })  : key = Value(key),
        value = Value(value);
  static Insertable<AppSetting> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AppSettingsCompanion copyWith(
      {Value<String>? key, Value<String>? value, Value<int>? rowid}) {
    return AppSettingsCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AppSettingsCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SolvedPuzzlesTable extends SolvedPuzzles
    with TableInfo<$SolvedPuzzlesTable, SolvedPuzzle> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SolvedPuzzlesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _moveIdMeta = const VerificationMeta('moveId');
  @override
  late final GeneratedColumn<int> moveId = GeneratedColumn<int>(
      'move_id', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultConstraints: GeneratedColumn.constraintIsAlways(
          'REFERENCES moves (id) ON DELETE CASCADE'));
  static const VerificationMeta _usernameMeta =
      const VerificationMeta('username');
  @override
  late final GeneratedColumn<String> username = GeneratedColumn<String>(
      'username', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _solvedAtMeta =
      const VerificationMeta('solvedAt');
  @override
  late final GeneratedColumn<int> solvedAt = GeneratedColumn<int>(
      'solved_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  static const VerificationMeta _attemptsMeta =
      const VerificationMeta('attempts');
  @override
  late final GeneratedColumn<int> attempts = GeneratedColumn<int>(
      'attempts', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(1));
  static const VerificationMeta _hintsUsedMeta =
      const VerificationMeta('hintsUsed');
  @override
  late final GeneratedColumn<int> hintsUsed = GeneratedColumn<int>(
      'hints_used', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _streakMeta = const VerificationMeta('streak');
  @override
  late final GeneratedColumn<int> streak = GeneratedColumn<int>(
      'streak', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(1));
  static const VerificationMeta _nextReviewAtMeta =
      const VerificationMeta('nextReviewAt');
  @override
  late final GeneratedColumn<int> nextReviewAt = GeneratedColumn<int>(
      'next_review_at', aliasedName, true,
      type: DriftSqlType.int, requiredDuringInsert: false);
  @override
  List<GeneratedColumn> get $columns =>
      [moveId, username, solvedAt, attempts, hintsUsed, streak, nextReviewAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'solved_puzzles';
  @override
  VerificationContext validateIntegrity(Insertable<SolvedPuzzle> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('move_id')) {
      context.handle(_moveIdMeta,
          moveId.isAcceptableOrUnknown(data['move_id']!, _moveIdMeta));
    }
    if (data.containsKey('username')) {
      context.handle(_usernameMeta,
          username.isAcceptableOrUnknown(data['username']!, _usernameMeta));
    } else if (isInserting) {
      context.missing(_usernameMeta);
    }
    if (data.containsKey('solved_at')) {
      context.handle(_solvedAtMeta,
          solvedAt.isAcceptableOrUnknown(data['solved_at']!, _solvedAtMeta));
    } else if (isInserting) {
      context.missing(_solvedAtMeta);
    }
    if (data.containsKey('attempts')) {
      context.handle(_attemptsMeta,
          attempts.isAcceptableOrUnknown(data['attempts']!, _attemptsMeta));
    }
    if (data.containsKey('hints_used')) {
      context.handle(_hintsUsedMeta,
          hintsUsed.isAcceptableOrUnknown(data['hints_used']!, _hintsUsedMeta));
    }
    if (data.containsKey('streak')) {
      context.handle(_streakMeta,
          streak.isAcceptableOrUnknown(data['streak']!, _streakMeta));
    }
    if (data.containsKey('next_review_at')) {
      context.handle(
          _nextReviewAtMeta,
          nextReviewAt.isAcceptableOrUnknown(
              data['next_review_at']!, _nextReviewAtMeta));
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {moveId};
  @override
  SolvedPuzzle map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SolvedPuzzle(
      moveId: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}move_id'])!,
      username: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}username'])!,
      solvedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}solved_at'])!,
      attempts: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}attempts'])!,
      hintsUsed: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}hints_used'])!,
      streak: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}streak'])!,
      nextReviewAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}next_review_at']),
    );
  }

  @override
  $SolvedPuzzlesTable createAlias(String alias) {
    return $SolvedPuzzlesTable(attachedDatabase, alias);
  }
}

class SolvedPuzzle extends DataClass implements Insertable<SolvedPuzzle> {
  final int moveId;
  final String username;
  final int solvedAt;
  final int attempts;
  final int hintsUsed;
  final int streak;
  final int? nextReviewAt;
  const SolvedPuzzle(
      {required this.moveId,
      required this.username,
      required this.solvedAt,
      required this.attempts,
      required this.hintsUsed,
      required this.streak,
      this.nextReviewAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['move_id'] = Variable<int>(moveId);
    map['username'] = Variable<String>(username);
    map['solved_at'] = Variable<int>(solvedAt);
    map['attempts'] = Variable<int>(attempts);
    map['hints_used'] = Variable<int>(hintsUsed);
    map['streak'] = Variable<int>(streak);
    if (!nullToAbsent || nextReviewAt != null) {
      map['next_review_at'] = Variable<int>(nextReviewAt);
    }
    return map;
  }

  SolvedPuzzlesCompanion toCompanion(bool nullToAbsent) {
    return SolvedPuzzlesCompanion(
      moveId: Value(moveId),
      username: Value(username),
      solvedAt: Value(solvedAt),
      attempts: Value(attempts),
      hintsUsed: Value(hintsUsed),
      streak: Value(streak),
      nextReviewAt: nextReviewAt == null && nullToAbsent
          ? const Value.absent()
          : Value(nextReviewAt),
    );
  }

  factory SolvedPuzzle.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SolvedPuzzle(
      moveId: serializer.fromJson<int>(json['moveId']),
      username: serializer.fromJson<String>(json['username']),
      solvedAt: serializer.fromJson<int>(json['solvedAt']),
      attempts: serializer.fromJson<int>(json['attempts']),
      hintsUsed: serializer.fromJson<int>(json['hintsUsed']),
      streak: serializer.fromJson<int>(json['streak']),
      nextReviewAt: serializer.fromJson<int?>(json['nextReviewAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'moveId': serializer.toJson<int>(moveId),
      'username': serializer.toJson<String>(username),
      'solvedAt': serializer.toJson<int>(solvedAt),
      'attempts': serializer.toJson<int>(attempts),
      'hintsUsed': serializer.toJson<int>(hintsUsed),
      'streak': serializer.toJson<int>(streak),
      'nextReviewAt': serializer.toJson<int?>(nextReviewAt),
    };
  }

  SolvedPuzzle copyWith(
          {int? moveId,
          String? username,
          int? solvedAt,
          int? attempts,
          int? hintsUsed,
          int? streak,
          Value<int?> nextReviewAt = const Value.absent()}) =>
      SolvedPuzzle(
        moveId: moveId ?? this.moveId,
        username: username ?? this.username,
        solvedAt: solvedAt ?? this.solvedAt,
        attempts: attempts ?? this.attempts,
        hintsUsed: hintsUsed ?? this.hintsUsed,
        streak: streak ?? this.streak,
        nextReviewAt:
            nextReviewAt.present ? nextReviewAt.value : this.nextReviewAt,
      );
  @override
  String toString() {
    return (StringBuffer('SolvedPuzzle(')
          ..write('moveId: $moveId, ')
          ..write('username: $username, ')
          ..write('solvedAt: $solvedAt, ')
          ..write('attempts: $attempts, ')
          ..write('hintsUsed: $hintsUsed, ')
          ..write('streak: $streak, ')
          ..write('nextReviewAt: $nextReviewAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
      moveId, username, solvedAt, attempts, hintsUsed, streak, nextReviewAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SolvedPuzzle &&
          other.moveId == this.moveId &&
          other.username == this.username &&
          other.solvedAt == this.solvedAt &&
          other.attempts == this.attempts &&
          other.hintsUsed == this.hintsUsed &&
          other.streak == this.streak &&
          other.nextReviewAt == this.nextReviewAt);
}

class SolvedPuzzlesCompanion extends UpdateCompanion<SolvedPuzzle> {
  final Value<int> moveId;
  final Value<String> username;
  final Value<int> solvedAt;
  final Value<int> attempts;
  final Value<int> hintsUsed;
  final Value<int> streak;
  final Value<int?> nextReviewAt;
  const SolvedPuzzlesCompanion({
    this.moveId = const Value.absent(),
    this.username = const Value.absent(),
    this.solvedAt = const Value.absent(),
    this.attempts = const Value.absent(),
    this.hintsUsed = const Value.absent(),
    this.streak = const Value.absent(),
    this.nextReviewAt = const Value.absent(),
  });
  SolvedPuzzlesCompanion.insert({
    this.moveId = const Value.absent(),
    required String username,
    required int solvedAt,
    this.attempts = const Value.absent(),
    this.hintsUsed = const Value.absent(),
    this.streak = const Value.absent(),
    this.nextReviewAt = const Value.absent(),
  })  : username = Value(username),
        solvedAt = Value(solvedAt);
  static Insertable<SolvedPuzzle> custom({
    Expression<int>? moveId,
    Expression<String>? username,
    Expression<int>? solvedAt,
    Expression<int>? attempts,
    Expression<int>? hintsUsed,
    Expression<int>? streak,
    Expression<int>? nextReviewAt,
  }) {
    return RawValuesInsertable({
      if (moveId != null) 'move_id': moveId,
      if (username != null) 'username': username,
      if (solvedAt != null) 'solved_at': solvedAt,
      if (attempts != null) 'attempts': attempts,
      if (hintsUsed != null) 'hints_used': hintsUsed,
      if (streak != null) 'streak': streak,
      if (nextReviewAt != null) 'next_review_at': nextReviewAt,
    });
  }

  SolvedPuzzlesCompanion copyWith(
      {Value<int>? moveId,
      Value<String>? username,
      Value<int>? solvedAt,
      Value<int>? attempts,
      Value<int>? hintsUsed,
      Value<int>? streak,
      Value<int?>? nextReviewAt}) {
    return SolvedPuzzlesCompanion(
      moveId: moveId ?? this.moveId,
      username: username ?? this.username,
      solvedAt: solvedAt ?? this.solvedAt,
      attempts: attempts ?? this.attempts,
      hintsUsed: hintsUsed ?? this.hintsUsed,
      streak: streak ?? this.streak,
      nextReviewAt: nextReviewAt ?? this.nextReviewAt,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (moveId.present) {
      map['move_id'] = Variable<int>(moveId.value);
    }
    if (username.present) {
      map['username'] = Variable<String>(username.value);
    }
    if (solvedAt.present) {
      map['solved_at'] = Variable<int>(solvedAt.value);
    }
    if (attempts.present) {
      map['attempts'] = Variable<int>(attempts.value);
    }
    if (hintsUsed.present) {
      map['hints_used'] = Variable<int>(hintsUsed.value);
    }
    if (streak.present) {
      map['streak'] = Variable<int>(streak.value);
    }
    if (nextReviewAt.present) {
      map['next_review_at'] = Variable<int>(nextReviewAt.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SolvedPuzzlesCompanion(')
          ..write('moveId: $moveId, ')
          ..write('username: $username, ')
          ..write('solvedAt: $solvedAt, ')
          ..write('attempts: $attempts, ')
          ..write('hintsUsed: $hintsUsed, ')
          ..write('streak: $streak, ')
          ..write('nextReviewAt: $nextReviewAt')
          ..write(')'))
        .toString();
  }
}

class $OpeningProgressTable extends OpeningProgress
    with TableInfo<$OpeningProgressTable, OpeningProgressData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OpeningProgressTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _lineIdMeta = const VerificationMeta('lineId');
  @override
  late final GeneratedColumn<String> lineId = GeneratedColumn<String>(
      'line_id', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _usernameMeta =
      const VerificationMeta('username');
  @override
  late final GeneratedColumn<String> username = GeneratedColumn<String>(
      'username', aliasedName, false,
      type: DriftSqlType.string, requiredDuringInsert: true);
  static const VerificationMeta _completedStepsMeta =
      const VerificationMeta('completedSteps');
  @override
  late final GeneratedColumn<int> completedSteps = GeneratedColumn<int>(
      'completed_steps', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _totalStepsMeta =
      const VerificationMeta('totalSteps');
  @override
  late final GeneratedColumn<int> totalSteps = GeneratedColumn<int>(
      'total_steps', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _drillAttemptsMeta =
      const VerificationMeta('drillAttempts');
  @override
  late final GeneratedColumn<int> drillAttempts = GeneratedColumn<int>(
      'drill_attempts', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _drillClearsMeta =
      const VerificationMeta('drillClears');
  @override
  late final GeneratedColumn<int> drillClears = GeneratedColumn<int>(
      'drill_clears', aliasedName, false,
      type: DriftSqlType.int,
      requiredDuringInsert: false,
      defaultValue: const Constant(0));
  static const VerificationMeta _bestAccuracyMeta =
      const VerificationMeta('bestAccuracy');
  @override
  late final GeneratedColumn<double> bestAccuracy = GeneratedColumn<double>(
      'best_accuracy', aliasedName, false,
      type: DriftSqlType.double,
      requiredDuringInsert: false,
      defaultValue: const Constant(0.0));
  static const VerificationMeta _lastPracticedAtMeta =
      const VerificationMeta('lastPracticedAt');
  @override
  late final GeneratedColumn<int> lastPracticedAt = GeneratedColumn<int>(
      'last_practiced_at', aliasedName, false,
      type: DriftSqlType.int, requiredDuringInsert: true);
  @override
  List<GeneratedColumn> get $columns => [
        lineId,
        username,
        completedSteps,
        totalSteps,
        drillAttempts,
        drillClears,
        bestAccuracy,
        lastPracticedAt
      ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'opening_progress';
  @override
  VerificationContext validateIntegrity(
      Insertable<OpeningProgressData> instance,
      {bool isInserting = false}) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('line_id')) {
      context.handle(_lineIdMeta,
          lineId.isAcceptableOrUnknown(data['line_id']!, _lineIdMeta));
    } else if (isInserting) {
      context.missing(_lineIdMeta);
    }
    if (data.containsKey('username')) {
      context.handle(_usernameMeta,
          username.isAcceptableOrUnknown(data['username']!, _usernameMeta));
    } else if (isInserting) {
      context.missing(_usernameMeta);
    }
    if (data.containsKey('completed_steps')) {
      context.handle(
          _completedStepsMeta,
          completedSteps.isAcceptableOrUnknown(
              data['completed_steps']!, _completedStepsMeta));
    }
    if (data.containsKey('total_steps')) {
      context.handle(
          _totalStepsMeta,
          totalSteps.isAcceptableOrUnknown(
              data['total_steps']!, _totalStepsMeta));
    }
    if (data.containsKey('drill_attempts')) {
      context.handle(
          _drillAttemptsMeta,
          drillAttempts.isAcceptableOrUnknown(
              data['drill_attempts']!, _drillAttemptsMeta));
    }
    if (data.containsKey('drill_clears')) {
      context.handle(
          _drillClearsMeta,
          drillClears.isAcceptableOrUnknown(
              data['drill_clears']!, _drillClearsMeta));
    }
    if (data.containsKey('best_accuracy')) {
      context.handle(
          _bestAccuracyMeta,
          bestAccuracy.isAcceptableOrUnknown(
              data['best_accuracy']!, _bestAccuracyMeta));
    }
    if (data.containsKey('last_practiced_at')) {
      context.handle(
          _lastPracticedAtMeta,
          lastPracticedAt.isAcceptableOrUnknown(
              data['last_practiced_at']!, _lastPracticedAtMeta));
    } else if (isInserting) {
      context.missing(_lastPracticedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {username, lineId};
  @override
  OpeningProgressData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OpeningProgressData(
      lineId: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}line_id'])!,
      username: attachedDatabase.typeMapping
          .read(DriftSqlType.string, data['${effectivePrefix}username'])!,
      completedSteps: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}completed_steps'])!,
      totalSteps: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}total_steps'])!,
      drillAttempts: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}drill_attempts'])!,
      drillClears: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}drill_clears'])!,
      bestAccuracy: attachedDatabase.typeMapping
          .read(DriftSqlType.double, data['${effectivePrefix}best_accuracy'])!,
      lastPracticedAt: attachedDatabase.typeMapping
          .read(DriftSqlType.int, data['${effectivePrefix}last_practiced_at'])!,
    );
  }

  @override
  $OpeningProgressTable createAlias(String alias) {
    return $OpeningProgressTable(attachedDatabase, alias);
  }
}

class OpeningProgressData extends DataClass
    implements Insertable<OpeningProgressData> {
  final String lineId;
  final String username;
  final int completedSteps;
  final int totalSteps;
  final int drillAttempts;
  final int drillClears;
  final double bestAccuracy;
  final int lastPracticedAt;
  const OpeningProgressData(
      {required this.lineId,
      required this.username,
      required this.completedSteps,
      required this.totalSteps,
      required this.drillAttempts,
      required this.drillClears,
      required this.bestAccuracy,
      required this.lastPracticedAt});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['line_id'] = Variable<String>(lineId);
    map['username'] = Variable<String>(username);
    map['completed_steps'] = Variable<int>(completedSteps);
    map['total_steps'] = Variable<int>(totalSteps);
    map['drill_attempts'] = Variable<int>(drillAttempts);
    map['drill_clears'] = Variable<int>(drillClears);
    map['best_accuracy'] = Variable<double>(bestAccuracy);
    map['last_practiced_at'] = Variable<int>(lastPracticedAt);
    return map;
  }

  OpeningProgressCompanion toCompanion(bool nullToAbsent) {
    return OpeningProgressCompanion(
      lineId: Value(lineId),
      username: Value(username),
      completedSteps: Value(completedSteps),
      totalSteps: Value(totalSteps),
      drillAttempts: Value(drillAttempts),
      drillClears: Value(drillClears),
      bestAccuracy: Value(bestAccuracy),
      lastPracticedAt: Value(lastPracticedAt),
    );
  }

  factory OpeningProgressData.fromJson(Map<String, dynamic> json,
      {ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OpeningProgressData(
      lineId: serializer.fromJson<String>(json['lineId']),
      username: serializer.fromJson<String>(json['username']),
      completedSteps: serializer.fromJson<int>(json['completedSteps']),
      totalSteps: serializer.fromJson<int>(json['totalSteps']),
      drillAttempts: serializer.fromJson<int>(json['drillAttempts']),
      drillClears: serializer.fromJson<int>(json['drillClears']),
      bestAccuracy: serializer.fromJson<double>(json['bestAccuracy']),
      lastPracticedAt: serializer.fromJson<int>(json['lastPracticedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'lineId': serializer.toJson<String>(lineId),
      'username': serializer.toJson<String>(username),
      'completedSteps': serializer.toJson<int>(completedSteps),
      'totalSteps': serializer.toJson<int>(totalSteps),
      'drillAttempts': serializer.toJson<int>(drillAttempts),
      'drillClears': serializer.toJson<int>(drillClears),
      'bestAccuracy': serializer.toJson<double>(bestAccuracy),
      'lastPracticedAt': serializer.toJson<int>(lastPracticedAt),
    };
  }

  OpeningProgressData copyWith(
          {String? lineId,
          String? username,
          int? completedSteps,
          int? totalSteps,
          int? drillAttempts,
          int? drillClears,
          double? bestAccuracy,
          int? lastPracticedAt}) =>
      OpeningProgressData(
        lineId: lineId ?? this.lineId,
        username: username ?? this.username,
        completedSteps: completedSteps ?? this.completedSteps,
        totalSteps: totalSteps ?? this.totalSteps,
        drillAttempts: drillAttempts ?? this.drillAttempts,
        drillClears: drillClears ?? this.drillClears,
        bestAccuracy: bestAccuracy ?? this.bestAccuracy,
        lastPracticedAt: lastPracticedAt ?? this.lastPracticedAt,
      );
  @override
  String toString() {
    return (StringBuffer('OpeningProgressData(')
          ..write('lineId: $lineId, ')
          ..write('username: $username, ')
          ..write('completedSteps: $completedSteps, ')
          ..write('totalSteps: $totalSteps, ')
          ..write('drillAttempts: $drillAttempts, ')
          ..write('drillClears: $drillClears, ')
          ..write('bestAccuracy: $bestAccuracy, ')
          ..write('lastPracticedAt: $lastPracticedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(lineId, username, completedSteps, totalSteps,
      drillAttempts, drillClears, bestAccuracy, lastPracticedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OpeningProgressData &&
          other.lineId == this.lineId &&
          other.username == this.username &&
          other.completedSteps == this.completedSteps &&
          other.totalSteps == this.totalSteps &&
          other.drillAttempts == this.drillAttempts &&
          other.drillClears == this.drillClears &&
          other.bestAccuracy == this.bestAccuracy &&
          other.lastPracticedAt == this.lastPracticedAt);
}

class OpeningProgressCompanion extends UpdateCompanion<OpeningProgressData> {
  final Value<String> lineId;
  final Value<String> username;
  final Value<int> completedSteps;
  final Value<int> totalSteps;
  final Value<int> drillAttempts;
  final Value<int> drillClears;
  final Value<double> bestAccuracy;
  final Value<int> lastPracticedAt;
  final Value<int> rowid;
  const OpeningProgressCompanion({
    this.lineId = const Value.absent(),
    this.username = const Value.absent(),
    this.completedSteps = const Value.absent(),
    this.totalSteps = const Value.absent(),
    this.drillAttempts = const Value.absent(),
    this.drillClears = const Value.absent(),
    this.bestAccuracy = const Value.absent(),
    this.lastPracticedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OpeningProgressCompanion.insert({
    required String lineId,
    required String username,
    this.completedSteps = const Value.absent(),
    this.totalSteps = const Value.absent(),
    this.drillAttempts = const Value.absent(),
    this.drillClears = const Value.absent(),
    this.bestAccuracy = const Value.absent(),
    required int lastPracticedAt,
    this.rowid = const Value.absent(),
  })  : lineId = Value(lineId),
        username = Value(username),
        lastPracticedAt = Value(lastPracticedAt);
  static Insertable<OpeningProgressData> custom({
    Expression<String>? lineId,
    Expression<String>? username,
    Expression<int>? completedSteps,
    Expression<int>? totalSteps,
    Expression<int>? drillAttempts,
    Expression<int>? drillClears,
    Expression<double>? bestAccuracy,
    Expression<int>? lastPracticedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (lineId != null) 'line_id': lineId,
      if (username != null) 'username': username,
      if (completedSteps != null) 'completed_steps': completedSteps,
      if (totalSteps != null) 'total_steps': totalSteps,
      if (drillAttempts != null) 'drill_attempts': drillAttempts,
      if (drillClears != null) 'drill_clears': drillClears,
      if (bestAccuracy != null) 'best_accuracy': bestAccuracy,
      if (lastPracticedAt != null) 'last_practiced_at': lastPracticedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OpeningProgressCompanion copyWith(
      {Value<String>? lineId,
      Value<String>? username,
      Value<int>? completedSteps,
      Value<int>? totalSteps,
      Value<int>? drillAttempts,
      Value<int>? drillClears,
      Value<double>? bestAccuracy,
      Value<int>? lastPracticedAt,
      Value<int>? rowid}) {
    return OpeningProgressCompanion(
      lineId: lineId ?? this.lineId,
      username: username ?? this.username,
      completedSteps: completedSteps ?? this.completedSteps,
      totalSteps: totalSteps ?? this.totalSteps,
      drillAttempts: drillAttempts ?? this.drillAttempts,
      drillClears: drillClears ?? this.drillClears,
      bestAccuracy: bestAccuracy ?? this.bestAccuracy,
      lastPracticedAt: lastPracticedAt ?? this.lastPracticedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (lineId.present) {
      map['line_id'] = Variable<String>(lineId.value);
    }
    if (username.present) {
      map['username'] = Variable<String>(username.value);
    }
    if (completedSteps.present) {
      map['completed_steps'] = Variable<int>(completedSteps.value);
    }
    if (totalSteps.present) {
      map['total_steps'] = Variable<int>(totalSteps.value);
    }
    if (drillAttempts.present) {
      map['drill_attempts'] = Variable<int>(drillAttempts.value);
    }
    if (drillClears.present) {
      map['drill_clears'] = Variable<int>(drillClears.value);
    }
    if (bestAccuracy.present) {
      map['best_accuracy'] = Variable<double>(bestAccuracy.value);
    }
    if (lastPracticedAt.present) {
      map['last_practiced_at'] = Variable<int>(lastPracticedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OpeningProgressCompanion(')
          ..write('lineId: $lineId, ')
          ..write('username: $username, ')
          ..write('completedSteps: $completedSteps, ')
          ..write('totalSteps: $totalSteps, ')
          ..write('drillAttempts: $drillAttempts, ')
          ..write('drillClears: $drillClears, ')
          ..write('bestAccuracy: $bestAccuracy, ')
          ..write('lastPracticedAt: $lastPracticedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$AppDatabase extends GeneratedDatabase {
  _$AppDatabase(QueryExecutor e) : super(e);
  late final $GamesTable games = $GamesTable(this);
  late final $MovesTable moves = $MovesTable(this);
  late final $AppSettingsTable appSettings = $AppSettingsTable(this);
  late final $SolvedPuzzlesTable solvedPuzzles = $SolvedPuzzlesTable(this);
  late final $OpeningProgressTable openingProgress =
      $OpeningProgressTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities =>
      [games, moves, appSettings, solvedPuzzles, openingProgress];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules(
        [
          WritePropagation(
            on: TableUpdateQuery.onTableName('games',
                limitUpdateKind: UpdateKind.delete),
            result: [
              TableUpdate('moves', kind: UpdateKind.delete),
            ],
          ),
          WritePropagation(
            on: TableUpdateQuery.onTableName('moves',
                limitUpdateKind: UpdateKind.delete),
            result: [
              TableUpdate('solved_puzzles', kind: UpdateKind.delete),
            ],
          ),
        ],
      );
}

import 'dart:math';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const AwdaApp());
}

const ink = Color(0xFF10231F);
const green = Color(0xFF123C32);
const green2 = Color(0xFF1B5B49);
const gold = Color(0xFFE4B86B);
const cream = Color(0xFFF4F0E6);
const muted = Color(0xFF9EADA6);

class AwdaApp extends StatelessWidget {
  const AwdaApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'دومينو العودة',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: ink,
        colorScheme: ColorScheme.fromSeed(seedColor: gold, brightness: Brightness.dark,
          surface: const Color(0xFF18332D)),
        fontFamily: 'Roboto',
      ),
      home: const Directionality(textDirection: TextDirection.rtl, child: HomePage()),
    );
  }
}

class Tile {
  final int a, b;
  const Tile(this.a, this.b);
  int get points => a + b;
  bool get isDouble => a == b;
  bool fits(int end) => a == end || b == end;
  Tile orient(int end, {required bool left}) {
    if (left) return b == end ? this : Tile(b, a);
    return a == end ? this : Tile(b, a);
  }
  @override
  bool operator ==(Object other) => other is Tile && other.a == a && other.b == b;
  @override
  int get hashCode => Object.hash(a, b);
  String get key => '$a-$b';
}

List<Tile> fullSet() {
  final result = <Tile>[];
  for (var a = 0; a <= 6; a++) {
    for (var b = a; b <= 6; b++) {
      result.add(Tile(a, b));
    }
  }
  return result;
}

class PlayedTile {
  final Tile tile;
  final int left, right;
  final int owner;
  const PlayedTile(this.tile, this.left, this.right, this.owner);
}

class PlayerState {
  final String name;
  final bool human;
  final List<Tile> hand;
  int score;
  PlayerState(this.name, this.human, this.hand, {this.score = 0});
}

enum Difficulty { easy, normal, expert }
enum Phase { playing, drawing, roundOver, matchOver }

class DominoGame {
  final int playerCount;
  final int target;
  final Difficulty difficulty;
  final List<PlayerState> players;
  final List<PlayedTile> chain = [];
  final List<Tile> stock;
  final Set<String> playedKeys = {};
  final Map<int, Set<int>> passedEnds = {};
  int turn = 0;
  int? winner;
  int roundNumber = 1;
  int? lastRoundWinner;
  String message = 'بدأت المباراة';
  String? roundReason;
  bool drawRequired = false;
  int? drawOwner;
  Phase phase = Phase.playing;
  bool isBlocked = false;

  DominoGame({
    required this.playerCount,
    required this.target,
    required this.difficulty,
    required this.players,
    required this.stock,
  });

  int get leftEnd => chain.isEmpty ? -1 : chain.first.left;
  int get rightEnd => chain.isEmpty ? -1 : chain.last.right;
  int get humanScore => players[0].score;
  bool get humanTurn => turn == 0 && phase == Phase.playing;

  static DominoGame create({
    required int playerCount,
    required int target,
    required Difficulty difficulty,
  }) {
    final random = Random();
    final tiles = fullSet()..shuffle(random);
    final players = <PlayerState>[];
    final names = playerCount == 2
        ? ['أنت', 'الروبوت']
        : ['أنت', 'الروبوت 1', 'الروبوت 2', 'الروبوت 3'];
    for (var p = 0; p < playerCount; p++) {
      players.add(PlayerState(names[p], p == 0, tiles.take(0).toList()));
    }
    var cursor = 0;
    for (final player in players) {
      player.hand.addAll(tiles.skip(cursor).take(7));
      cursor += 7;
    }
    final stock = playerCount == 2 ? tiles.skip(cursor).toList() : <Tile>[];
    final game = DominoGame(
      playerCount: playerCount,
      target: target,
      difficulty: difficulty,
      players: players,
      stock: stock,
    );
    game._chooseStartingPlayer();
    return game;
  }

  void _chooseStartingPlayer() {
    Tile? best;
    var owner = 0;
    for (var p = 0; p < players.length; p++) {
      for (final tile in players[p].hand) {
        if (tile.isDouble && (best == null || tile.a > best.a)) {
          best = tile;
          owner = p;
        }
      }
    }
    if (best == null) {
      var high = -1;
      for (var p = 0; p < players.length; p++) {
        for (final tile in players[p].hand) {
          if (tile.points > high) {
            high = tile.points;
            best = tile;
            owner = p;
          }
        }
      }
    }
    turn = owner;
    if (best != null) {
      play(owner, best, first: true);
    }
  }

  List<Tile> legalMoves(int player) {
    final hand = players[player].hand;
    if (chain.isEmpty) return hand;
    return hand.where((t) => t.fits(leftEnd) || t.fits(rightEnd)).toList();
  }

  bool canPlay(Tile tile, int player) => legalMoves(player).contains(tile);

  void play(int player, Tile tile, {bool first = false, bool left = false}) {
    if (phase != Phase.playing || player != turn || !players[player].hand.contains(tile)) return;
    var oriented = tile;
    if (chain.isEmpty) {
      chain.add(PlayedTile(tile, tile.a, tile.b, player));
    } else if (left || tile.fits(leftEnd) && !tile.fits(rightEnd)) {
      if (!tile.fits(leftEnd)) return;
      oriented = tile.orient(leftEnd, left: true);
      chain.insert(0, PlayedTile(tile, oriented.a, oriented.b, player));
    } else {
      if (!tile.fits(rightEnd)) {
        if (!tile.fits(leftEnd)) return;
        oriented = tile.orient(leftEnd, left: true);
        chain.insert(0, PlayedTile(tile, oriented.a, oriented.b, player));
      } else {
        oriented = tile.orient(rightEnd, left: false);
        chain.add(PlayedTile(tile, oriented.a, oriented.b, player));
      }
    }
    players[player].hand.remove(tile);
    playedKeys.add(tile.key);
    drawRequired = false;
    drawOwner = null;
    message = player == 0 ? 'لعبت ${tile.a} | ${tile.b}' : '${players[player].name} لعب حجراً';
    if (players[player].hand.isEmpty) {
      _finishRound(player, 'دومينو');
      return;
    }
    turn = (turn + 1) % players.length;
    _checkAllBlocked();
  }

  void drawOne(int player) {
    if (player != turn || player != 0 || playerCount != 2 || stock.isEmpty || phase != Phase.playing) return;
    final tile = stock.removeLast();
    players[player].hand.add(tile);
    message = 'سحبت حجراً';
    if (tile.fits(leftEnd) || tile.fits(rightEnd)) {
      drawRequired = false;
      drawOwner = null;
      message = 'وجدت حجراً صالحاً للعب';
    } else {
      drawRequired = true;
      drawOwner = player;
      message = 'الحجر غير صالح، اسحب مرة أخرى';
    }
  }

  void drawForBot(int player) {
    while (stock.isNotEmpty && legalMoves(player).isEmpty) {
      players[player].hand.add(stock.removeLast());
    }
  }

  void pass(int player) {
    if (player != turn || phase != Phase.playing) return;
    if (legalMoves(player).isNotEmpty) return;
    if (playerCount == 2 && stock.isNotEmpty) return;
    passedEnds.putIfAbsent(player, () => <int>{}).addAll({leftEnd, rightEnd});
    message = player == 0 ? 'مررت الدور' : '${players[player].name} مرر الدور';
    turn = (turn + 1) % players.length;
    _checkAllBlocked();
  }

  void _checkAllBlocked() {
    if (phase != Phase.playing) return;
    if (playerCount == 2 && stock.isNotEmpty) {
      for (var i = 0; i < players.length; i++) {
        if (legalMoves(i).isEmpty) return;
      }
    }
    final noMoves = players.every((p) => p.hand.every((t) => !t.fits(leftEnd) && !t.fits(rightEnd)));
    if (noMoves && (playerCount == 4 || stock.isEmpty)) {
      isBlocked = true;
      var low = 1 << 30;
      var winners = <int>[];
      for (var i = 0; i < players.length; i++) {
        final sum = players[i].hand.fold<int>(0, (s, t) => s + t.points);
        if (sum < low) {
          low = sum;
          winners = [i];
        } else if (sum == low) {
          winners.add(i);
        }
      }
      if (winners.length == 1) {
        _finishRound(winners.first, 'إغلاق');
      } else {
        phase = Phase.roundOver;
        roundReason = 'تعادل في الإغلاق';
        lastRoundWinner = null;
        message = 'انتهت الجولة بالتعادل';
      }
    }
  }

  void _finishRound(int player, String reason) {
    final gained = players.asMap().entries
        .where((e) => e.key != player)
        .fold<int>(0, (sum, e) => sum + e.value.hand.fold<int>(0, (s, t) => s + t.points));
    players[player].score += gained;
    lastRoundWinner = player;
    roundReason = reason;
    phase = players[player].score >= target ? Phase.matchOver : Phase.roundOver;
    message = '${players[player].name} فاز بالجولة';
  }

  int remainingPoints(int player) => players[player].hand.fold(0, (s, t) => s + t.points);

  void nextRound() {
    final oldScores = players.map((p) => p.score).toList();
    final next = DominoGame.create(playerCount: playerCount, target: target, difficulty: difficulty);
    for (var i = 0; i < players.length; i++) {
      players[i].hand
        ..clear()
        ..addAll(next.players[i].hand);
      players[i].score = oldScores[i];
    }
    stock
      ..clear()
      ..addAll(next.stock);
    chain
      ..clear()
      ..addAll(next.chain);
    playedKeys
      ..clear()
      ..addAll(next.playedKeys);
    passedEnds.clear();
    turn = next.turn;
    roundNumber++;
    phase = Phase.playing;
    roundReason = null;
    lastRoundWinner = null;
    drawRequired = false;
    drawOwner = null;
    isBlocked = false;
    message = 'الجولة $roundNumber';
  }

  Tile chooseBotMove(int player) {
    final moves = legalMoves(player);
    if (moves.isEmpty) throw StateError('No legal move');
    if (difficulty == Difficulty.easy) return moves[Random().nextInt(moves.length)];
    final hand = players[player].hand;
    double score(Tile t) {
      var value = t.points * 0.8 + (t.isDouble ? 2.0 : 0);
      final remaining = hand.where((x) => x != t).toList();
      final left = chain.isEmpty ? t.a : leftEnd;
      final right = chain.isEmpty ? t.b : rightEnd;
      final newLeft = t.fits(left) ? (t.a == left ? t.b : t.a) : left;
      final newRight = t.fits(right) ? (t.a == right ? t.b : t.a) : right;
      final flexibility = remaining.where((x) => x.fits(newLeft) || x.fits(newRight)).length;
      value += flexibility * (difficulty == Difficulty.expert ? 1.2 : 0.65);
      if (difficulty == Difficulty.expert) {
        final opponent = (player + 1) % players.length;
        final knownPass = passedEnds[opponent] ?? {};
        if (knownPass.contains(newLeft) || knownPass.contains(newRight)) value += 3.0;
        final unseen = fullSet().where((x) => !playedKeys.contains(x.key) && !hand.contains(x)).toList();
        final leftCount = unseen.where((x) => x.fits(newLeft)).length;
        final rightCount = unseen.where((x) => x.fits(newRight)).length;
        value -= (leftCount + rightCount) * 0.08;
      }
      return value;
    }
    moves.sort((a, b) => score(b).compareTo(score(a)));
    if (difficulty == Difficulty.normal && moves.length > 1 && Random().nextDouble() < 0.25) {
      return moves[Random().nextInt(min(2, moves.length))];
    }
    return moves.first;
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int playerCount = 2;
  Difficulty difficulty = Difficulty.normal;
  final targetController = TextEditingController(text: '100');
  bool sound = true;
  int games = 0, wins = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }
  Future<void> _load() async {
    final p = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      targetController.text = '${p.getInt('target') ?? 100}';
      playerCount = p.getInt('players') ?? 2;
      difficulty = Difficulty.values[p.getInt('difficulty') ?? 1];
      sound = p.getBool('sound') ?? true;
      games = p.getInt('games') ?? 0;
      wins = p.getInt('wins') ?? 0;
    });
  }
  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setInt('target', int.tryParse(targetController.text) ?? 100);
    await p.setInt('players', playerCount);
    await p.setInt('difficulty', difficulty.index);
    await p.setBool('sound', sound);
  }
  void _start() {
    final target = int.tryParse(targetController.text.trim());
    if (target == null || target < 1 || target > 1000000000) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('أدخل هدف نقاط صحيحاً أكبر من صفر')));
      return;
    }
    _save();
    Navigator.push(context, MaterialPageRoute(builder: (_) => GamePage(
      playerCount: playerCount, target: target, difficulty: difficulty,
    )));
  }
  @override
  void dispose() {
    targetController.dispose();
    super.dispose();
  }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Stack(children: [
          Positioned(top: -100, left: -80, child: _glow(260, const Color(0xFF1D6B52).withOpacity(.18))),
          Positioned(bottom: -130, right: -90, child: _glow(300, gold.withOpacity(.08))),
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 28),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Container(width: 48, height: 48, decoration: BoxDecoration(color: gold.withOpacity(.14), borderRadius: BorderRadius.circular(16)),
                  child: const Icon(Icons.grid_view_rounded, color: gold, size: 27)),
                const SizedBox(width: 12),
                const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('DOMINO AL-AWDA', style: TextStyle(color: gold, fontSize: 11, letterSpacing: 2.2, fontWeight: FontWeight.w800)),
                  Text('دومينو العودة', style: TextStyle(fontSize: 25, fontWeight: FontWeight.w900)),
                ]),
                const Spacer(),
                IconButton(onPressed: _showSettings, icon: const Icon(Icons.tune_rounded, color: muted)),
              ]),
              const SizedBox(height: 26),
              Container(
                height: 190,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(26),
                  gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF245C49), Color(0xFF102C25)]),
                  border: Border.all(color: gold.withOpacity(.22)),
                ),
                child: Stack(children: [
                  Positioned(right: 18, top: 15, child: Text('01 / OFFLINE GAME', style: TextStyle(color: Colors.white.withOpacity(.45), fontSize: 10, letterSpacing: 1.6))),
                  const Positioned(right: 22, top: 48, child: Text('الطاولة لك.', style: TextStyle(fontSize: 31, fontWeight: FontWeight.w900))),
                  const Positioned(right: 23, top: 94, child: Text('خطّط لحركتك، وأغلق الجولة.', style: TextStyle(color: Color(0xFFCAD9D1), fontSize: 13))),
                  Positioned(left: 25, bottom: 25, child: Transform.rotate(angle: -.18, child: _dominoFace(6, 6, width: 48, height: 92))),
                  Positioned(left: 82, bottom: 20, child: Transform.rotate(angle: .13, child: _dominoFace(2, 5, width: 48, height: 92))),
                  Positioned(left: 139, bottom: 24, child: Transform.rotate(angle: -.08, child: _dominoFace(1, 4, width: 48, height: 92))),
                ]),
              ),
              const SizedBox(height: 25),
              _sectionTitle('إعداد المباراة', 'خصص الطاولة قبل البدء'),
              const SizedBox(height: 13),
              _panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Text('عدد اللاعبين', style: TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 11),
                Row(children: [
                  Expanded(child: _choice('1 ضد 1', 'سحب متاح', playerCount == 2, () => setState(() => playerCount = 2), Icons.person)),
                  const SizedBox(width: 10),
                  Expanded(child: _choice('1 ضد 3', '4 لاعبين', playerCount == 4, () => setState(() => playerCount = 4), Icons.groups_2)),
                ]),
                const SizedBox(height: 18),
                const Text('مستوى الروبوتات', style: TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 10),
                Row(children: [
                  _difficultyChip(Difficulty.easy, 'مبتدئ'),
                  const SizedBox(width: 7),
                  _difficultyChip(Difficulty.normal, 'متوسط'),
                  const SizedBox(width: 7),
                  _difficultyChip(Difficulty.expert, 'محترف'),
                ]),
                const SizedBox(height: 18),
                const Text('هدف نقاط المباراة', style: TextStyle(fontWeight: FontWeight.w800)),
                const SizedBox(height: 9),
                TextField(
                  controller: targetController,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, letterSpacing: 1),
                  decoration: InputDecoration(
                    suffixText: 'نقطة',
                    hintText: 'مثال: 100',
                    filled: true,
                    fillColor: ink.withOpacity(.55),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                    contentPadding: const EdgeInsets.symmetric(vertical: 15, horizontal: 15),
                  ),
                ),
                const SizedBox(height: 9),
                Text(playerCount == 2
                  ? '7 أحجار لكل لاعب • 14 حجرًا للسحب'
                  : '7 أحجار لكل لاعب • لا توجد كومة سحب',
                  style: const TextStyle(color: muted, fontSize: 12)),
              ])),
              const SizedBox(height: 19),
              FilledButton(
                onPressed: _start,
                style: FilledButton.styleFrom(backgroundColor: gold, foregroundColor: ink, padding: const EdgeInsets.symmetric(vertical: 17), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.play_arrow_rounded, size: 25),
                  SizedBox(width: 8),
                  Text('ابدأ المباراة', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 17)),
                ]),
              ),
              const SizedBox(height: 19),
              Row(children: [
                Expanded(child: _statCard('المباريات', '$games', Icons.sports_esports_rounded)),
                const SizedBox(width: 9),
                Expanded(child: _statCard('انتصاراتك', '$wins', Icons.emoji_events_rounded)),
                const SizedBox(width: 9),
                Expanded(child: _statCard('الاتصال', 'Offline', Icons.wifi_off_rounded)),
              ]),
              const SizedBox(height: 22),
              Center(child: Text('DOMINO AL-AWDA  •  VERSION 1.0', style: TextStyle(color: muted.withOpacity(.65), fontSize: 9, letterSpacing: 1.5))),
            ]),
          ),
        ]),
      ),
    );
  }

  void _showSettings() {
    showModalBottomSheet(context: context, backgroundColor: const Color(0xFF18332D), builder: (_) => StatefulBuilder(builder: (context, setModal) => Padding(
      padding: const EdgeInsets.all(22),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('الإعدادات العامة', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 20)),
        SwitchListTile(title: const Text('المؤثرات الصوتية'), subtitle: const Text('جاهز للتفعيل عند إضافة الأصوات'), value: sound, onChanged: (v) { setState(() => sound = v); setModal(() {}); _save(); }),
        const SizedBox(height: 10),
      ]),
    )));
  }

  Widget _sectionTitle(String title, String subtitle) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text(title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
    const SizedBox(height: 3),
    Text(subtitle, style: const TextStyle(color: muted, fontSize: 12)),
  ]);
  Widget _panel(Widget child) => Container(padding: const EdgeInsets.all(17), decoration: BoxDecoration(color: const Color(0xFF18332D), borderRadius: BorderRadius.circular(21), border: Border.all(color: Colors.white.withOpacity(.055))), child: child);
  Widget _choice(String title, String sub, bool selected, VoidCallback onTap, IconData icon) => InkWell(onTap: onTap, borderRadius: BorderRadius.circular(15), child: Container(padding: const EdgeInsets.all(13), decoration: BoxDecoration(color: selected ? gold.withOpacity(.13) : ink.withOpacity(.45), borderRadius: BorderRadius.circular(15), border: Border.all(color: selected ? gold : Colors.white.withOpacity(.07))), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
    Icon(icon, color: selected ? gold : muted, size: 21), const SizedBox(height: 9),
    Text(title, style: TextStyle(fontWeight: FontWeight.w900, color: selected ? gold : Colors.white)),
    Text(sub, style: const TextStyle(fontSize: 10, color: muted)),
  ])));
  Widget _difficultyChip(Difficulty d, String label) => Expanded(child: InkWell(onTap: () => setState(() => difficulty = d), borderRadius: BorderRadius.circular(12), child: Container(padding: const EdgeInsets.symmetric(vertical: 11), decoration: BoxDecoration(color: difficulty == d ? gold.withOpacity(.15) : ink.withOpacity(.45), borderRadius: BorderRadius.circular(12), border: Border.all(color: difficulty == d ? gold : Colors.white.withOpacity(.06))), child: Center(child: Text(label, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: difficulty == d ? gold : muted))))));
  Widget _statCard(String label, String value, IconData icon) => Container(padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 8), decoration: BoxDecoration(color: const Color(0xFF18332D), borderRadius: BorderRadius.circular(15)), child: Column(children: [
    Icon(icon, color: gold, size: 18), const SizedBox(height: 7),
    Text(value, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14)),
    Text(label, style: const TextStyle(color: muted, fontSize: 10)),
  ]));
}

class GamePage extends StatefulWidget {
  final int playerCount, target;
  final Difficulty difficulty;
  const GamePage({super.key, required this.playerCount, required this.target, required this.difficulty});
  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage> {
  late DominoGame game;
  bool botBusy = false;
  final List<String> log = [];
  @override
  void initState() {
    super.initState();
    game = DominoGame.create(playerCount: widget.playerCount, target: widget.target, difficulty: widget.difficulty);
    _record(game.message);
    WidgetsBinding.instance.addPostFrameCallback((_) => _runBots());
  }

  void _record(String text) {
    log.insert(0, text);
    if (log.length > 12) log.removeLast();
  }

  Future<void> _runBots() async {
    if (!mounted || botBusy) return;
    botBusy = true;
    while (mounted && game.phase == Phase.playing && game.turn != 0) {
      await Future.delayed(const Duration(milliseconds: 650));
      if (!mounted || game.phase != Phase.playing) break;
      final p = game.turn;
      if (game.legalMoves(p).isEmpty && widget.playerCount == 2 && game.stock.isNotEmpty) {
        game.drawForBot(p);
      }
      if (game.legalMoves(p).isNotEmpty) {
        final tile = game.chooseBotMove(p);
        game.play(p, tile, left: game.chain.isNotEmpty && tile.fits(game.leftEnd) && !tile.fits(game.rightEnd));
      } else {
        game.pass(p);
      }
      _record(game.message);
      if (game.phase == Phase.roundOver || game.phase == Phase.matchOver) break;
      if (game.turn == 0) break;
      if (game.playerCount == 2 && game.stock.isNotEmpty && game.legalMoves(game.turn).isEmpty) {
        game.drawForBot(game.turn);
      }
      setState(() {});
    }
    botBusy = false;
    if (mounted) setState(() {});
  }

  void _humanPlay(Tile tile) {
    if (!game.humanTurn || game.drawRequired || !game.canPlay(tile, 0)) return;
    setState(() {
      game.play(0, tile, left: game.chain.isNotEmpty && tile.fits(game.leftEnd) && !tile.fits(game.rightEnd));
      _record(game.message);
    });
    _afterHuman();
  }

  void _draw() {
    if (!game.humanTurn || widget.playerCount != 2 || game.stock.isEmpty) return;
    setState(() {
      game.drawOne(0);
      _record(game.message);
    });
    if (!game.drawRequired && game.legalMoves(0).isNotEmpty) {
      // The player chooses the newly drawn playable tile from their hand.
    } else if (game.stock.isEmpty && game.legalMoves(0).isEmpty) {
      setState(() {
        game.pass(0);
        _record(game.message);
      });
      _afterHuman();
    }
  }

  void _pass() {
    setState(() {
      game.pass(0);
      _record(game.message);
    });
    _afterHuman();
  }

  void _afterHuman() {
    if (game.phase == Phase.roundOver || game.phase == Phase.matchOver) {
      _saveResult();
    } else {
      _runBots();
    }
  }

  Future<void> _saveResult() async {
    final p = await SharedPreferences.getInstance();
    final g = p.getInt('games') ?? 0;
    await p.setInt('games', g + 1);
    if (game.lastRoundWinner == 0) {
      await p.setInt('wins', (p.getInt('wins') ?? 0) + 1);
    }
  }

  void _nextRound() {
    setState(() {
      game.nextRound();
      log.clear();
      _record('بدأت الجولة ${game.roundNumber}');
    });
    _runBots();
  }

  @override
  Widget build(BuildContext context) {
    final isOver = game.phase == Phase.roundOver || game.phase == Phase.matchOver;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: ink,
        title: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('دومينو العودة', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
          Text('المباراة جارية', style: TextStyle(color: muted, fontSize: 10)),
        ]),
        actions: [
          IconButton(onPressed: _showLog, icon: const Icon(Icons.history_rounded)),
          IconButton(onPressed: _confirmExit, icon: const Icon(Icons.close_rounded)),
        ],
      ),
      body: SafeArea(child: Column(children: [
        _scoreStrip(),
        Expanded(child: Container(
          margin: const EdgeInsets.fromLTRB(10, 7, 10, 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(23),
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF1A5945), Color(0xFF0C3027)]),
            border: Border.all(color: gold.withOpacity(.13)),
          ),
          child: Column(children: [
            const SizedBox(height: 12),
            _opponents(),
            const Spacer(),
            _board(),
            const Spacer(),
            _turnLabel(),
            const SizedBox(height: 12),
          ]),
        )),
        _handPanel(),
        if (isOver) _roundDialogBar(),
      ])),
    );
  }

  Widget _scoreStrip() => Container(
    margin: const EdgeInsets.fromLTRB(12, 7, 12, 0),
    padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 13),
    decoration: BoxDecoration(color: const Color(0xFF18332D), borderRadius: BorderRadius.circular(15)),
    child: Row(children: [
      _miniStat('نقاطك', '${game.players[0].score}'),
      const Spacer(),
      _miniStat('الجولة', '${game.roundNumber}'),
      const Spacer(),
      _miniStat('الهدف', '${game.target}'),
      const Spacer(),
      _miniStat('السحب', widget.playerCount == 2 ? '${game.stock.length}' : 'غير متاح'),
    ]),
  );
  Widget _miniStat(String label, String value) => Row(children: [
    Text('$label: ', style: const TextStyle(color: muted, fontSize: 11)),
    Text(value, style: const TextStyle(color: gold, fontWeight: FontWeight.w900, fontSize: 12)),
  ]);

  Widget _opponents() {
    final others = List.generate(game.players.length - 1, (i) => i + 1);
    return Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: others.map((i) {
      final p = game.players[i];
      final active = game.turn == i && game.phase == Phase.playing;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(color: active ? gold.withOpacity(.16) : ink.withOpacity(.35), borderRadius: BorderRadius.circular(13), border: Border.all(color: active ? gold : Colors.white.withOpacity(.08))),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.smart_toy_rounded, size: 17, color: active ? gold : muted),
          const SizedBox(width: 6),
          Text(p.name, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: active ? gold : Colors.white)),
          const SizedBox(width: 7),
          Text('${p.hand.length} ◈', style: const TextStyle(fontSize: 10, color: muted)),
          const SizedBox(width: 6),
          Text('${p.score}', style: const TextStyle(fontSize: 11, color: gold, fontWeight: FontWeight.w900)),
        ]),
      );
    }).toList());
  }

  Widget _board() {
    if (game.chain.isEmpty) return const Text('ابدأ اللعب', style: TextStyle(color: Colors.white70));
    return SizedBox(
      height: 150,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        reverse: true,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        itemCount: game.chain.length,
        itemBuilder: (_, i) {
          final item = game.chain[i];
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 2),
            child: _dominoFace(item.left, item.right, width: 43, height: 83),
          );
        },
      ),
    );
  }

  Widget _turnLabel() {
    final text = game.phase != Phase.playing
      ? (game.phase == Phase.matchOver ? 'انتهت المباراة' : 'انتهت الجولة')
      : game.turn == 0 ? 'دورك الآن' : 'دور ${game.players[game.turn].name}';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 9),
      decoration: BoxDecoration(color: ink.withOpacity(.55), borderRadius: BorderRadius.circular(30)),
      child: Text(text, style: const TextStyle(color: gold, fontWeight: FontWeight.w800, fontSize: 12)),
    );
  }

  Widget _handPanel() {
    final hand = game.players[0].hand;
    final legal = game.legalMoves(0);
    final canDraw = game.humanTurn && widget.playerCount == 2 && game.stock.isNotEmpty && legal.isEmpty;
    final canPass = game.humanTurn && legal.isEmpty && (widget.playerCount == 4 || game.stock.isEmpty);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 11, 12, 13),
      decoration: const BoxDecoration(color: Color(0xFF10231F), border: Border(top: BorderSide(color: Colors.white12))),
      child: Column(children: [
        Row(children: [
          const Text('أحجارك', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
          const SizedBox(width: 8),
          Text('${hand.length} أحجار', style: const TextStyle(color: muted, fontSize: 11)),
          const Spacer(),
          if (canDraw) Text('اسحب حتى تجد حجراً مناسباً', style: const TextStyle(color: gold, fontSize: 10)),
          if (game.drawRequired) const Text('تابع السحب', style: TextStyle(color: gold, fontSize: 10)),
        ]),
        const SizedBox(height: 11),
        SizedBox(
          height: 82,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: hand.length,
            separatorBuilder: (_, __) => const SizedBox(width: 7),
            itemBuilder: (_, i) {
              final t = hand[i];
              final playable = game.humanTurn && !game.drawRequired && legal.contains(t);
              return Opacity(
                opacity: game.humanTurn && !playable ? .55 : 1,
                child: InkWell(
                  onTap: playable ? () => _humanPlay(t) : null,
                  borderRadius: BorderRadius.circular(9),
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: playable ? gold : Colors.white24, width: playable ? 2 : 1),
                      boxShadow: playable ? [BoxShadow(color: gold.withOpacity(.16), blurRadius: 10)] : [],
                    ),
                    child: _dominoFace(t.a, t.b, width: 43, height: 78),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: OutlinedButton.icon(
            onPressed: canDraw ? _draw : null,
            icon: const Icon(Icons.add_circle_outline, size: 17),
            label: Text(game.drawRequired ? 'اسحب مجدداً' : 'سحب حجر'),
            style: OutlinedButton.styleFrom(foregroundColor: gold, side: BorderSide(color: gold.withOpacity(.5)), padding: const EdgeInsets.symmetric(vertical: 11)),
          )),
          const SizedBox(width: 9),
          Expanded(child: OutlinedButton.icon(
            onPressed: canPass ? _pass : null,
            icon: const Icon(Icons.skip_next_rounded, size: 18),
            label: const Text('تمرير الدور'),
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white70, side: const BorderSide(color: Colors.white24), padding: const EdgeInsets.symmetric(vertical: 11)),
          )),
        ]),
      ]),
    );
  }

  Widget _roundDialogBar() {
    final winner = game.lastRoundWinner;
    final winnerName = winner == null ? 'تعادل' : game.players[winner].name;
    final isMatch = game.phase == Phase.matchOver;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(color: const Color(0xFF25483D), borderRadius: BorderRadius.circular(18), border: Border.all(color: gold.withOpacity(.45))),
      child: Column(children: [
        Icon(isMatch && winner == 0 ? Icons.emoji_events_rounded : Icons.flag_rounded, color: gold, size: 29),
        const SizedBox(height: 5),
        Text(isMatch ? (winner == 0 ? 'فزت بالمباراة!' : 'انتهت المباراة') : 'انتهت الجولة', style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
        Text('$winnerName • ${game.roundReason ?? ''}', style: const TextStyle(color: muted, fontSize: 12)),
        const SizedBox(height: 10),
        if (!isMatch)
          FilledButton(onPressed: _nextRound, style: FilledButton.styleFrom(backgroundColor: gold, foregroundColor: ink), child: const Text('الجولة التالية'))
        else
          FilledButton(onPressed: () => Navigator.pop(context), style: FilledButton.styleFrom(backgroundColor: gold, foregroundColor: ink), child: const Text('العودة للقائمة')),
      ]),
    );
  }

  void _showLog() {
    showModalBottomSheet(context: context, backgroundColor: const Color(0xFF18332D), builder: (_) => SizedBox(height: 360, child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('سجل المباراة', style: TextStyle(fontWeight: FontWeight.w900, fontSize: 19)),
        const SizedBox(height: 12),
        Expanded(child: ListView(children: log.map((e) => ListTile(dense: true, leading: const Icon(Icons.circle, color: gold, size: 8), title: Text(e, style: const TextStyle(fontSize: 13)))).toList())),
      ]),
    )));
  }

  void _confirmExit() {
    showDialog(context: context, builder: (_) => AlertDialog(
      backgroundColor: const Color(0xFF18332D),
      title: const Text('إنهاء المباراة؟'),
      content: const Text('ستعود إلى القائمة الرئيسية.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('متابعة اللعب')),
        FilledButton(onPressed: () { Navigator.pop(context); Navigator.pop(context); }, child: const Text('إنهاء')),
      ],
    ));
  }
}

Widget _dominoFace(int a, int b, {double width = 46, double height = 84}) {
  return Container(
    width: width,
    height: height,
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: cream,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: const Color(0xFFD4CBB8), width: 1),
      boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 5, offset: Offset(1, 2))],
    ),
    child: Column(children: [
      Expanded(child: _pips(a)),
      Container(height: 1.4, color: const Color(0xFFB8AE9B), margin: const EdgeInsets.symmetric(vertical: 2)),
      Expanded(child: _pips(b)),
    ]),
  );
}

Widget _pips(int value) {
  const positions = {
    0: <int>[],
    1: [4],
    2: [0, 8],
    3: [0, 4, 8],
    4: [0, 2, 6, 8],
    5: [0, 2, 4, 6, 8],
    6: [0, 2, 3, 5, 6, 8],
  };
  final active = positions[value]!;
  return GridView.count(
    physics: const NeverScrollableScrollPhysics(),
    crossAxisCount: 3,
    padding: EdgeInsets.zero,
    mainAxisSpacing: 0,
    crossAxisSpacing: 0,
    children: List.generate(9, (i) => Center(
      child: active.contains(i)
        ? Container(width: 5.5, height: 5.5, decoration: const BoxDecoration(color: Color(0xFF26352F), shape: BoxShape.circle))
        : const SizedBox.shrink(),
    )),
  );
}

Widget _glow(double size, Color color) => Container(width: size, height: size, decoration: BoxDecoration(shape: BoxShape.circle, color: color, boxShadow: [BoxShadow(color: color, blurRadius: 70, spreadRadius: 25)]));
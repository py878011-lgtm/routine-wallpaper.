import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const gold = Color(0xFFE2C06A);
const channel = MethodChannel('routine/wallpaper');

const rewards = [
  ['eagle', 'I rule the sky.\nMy eyes miss nothing.'],
  ['lion', 'I lead.\nOthers follow.'],
  ['wolf', 'My pack is my power.'],
  ['cheetah', 'Catch me if you can.'],
  ['tiger', 'I hunt alone.\nI fear no one.'],
  ['elephant', 'My strength moves mountains.'],
  ['car', 'Built to lead,\nnot to follow.'],
];

void main() => runApp(MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        colorSchemeSeed: gold,
        scaffoldBackgroundColor: Colors.black,
      ),
      home: const Home(),
    ));

String key(DateTime d) => d.toIso8601String().substring(0, 10);
DateTime today() {
  final n = DateTime.now();
  return DateTime.utc(n.year, n.month, n.day);
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> with WidgetsBindingObserver {
  SharedPreferences? prefs;
  List<String> tasks = [];
  Set<String> ticked = {};
  Set<String> done = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) load();
  }

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    if (p.getString('start') == null) await p.setString('start', key(today()));
    final sameDay = p.getString('tickDate') == key(today());
    if (!mounted) return;
    setState(() {
      prefs = p;
      tasks = p.getStringList('tasks') ?? ['Study', 'Fitness', 'Work'];
      ticked = sameDay ? (p.getStringList('ticked') ?? []).toSet() : {};
      done = (p.getStringList('done') ?? []).toSet();
    });
  }

  Future<void> save() async {
    final p = prefs!;
    await p.setStringList('tasks', tasks);
    await p.setString('tickDate', key(today()));
    await p.setStringList('ticked', ticked.toList());
    await p.setStringList('done', done.toList());
  }

  Future<void> update() async {
    final day = key(today());
    final complete = tasks.isNotEmpty && tasks.every(ticked.contains);
    complete ? done.add(day) : done.remove(day);
    setState(() {});
    await save();
    if (complete && prefs!.getString('applied') != day) await applyWallpaper();
  }

  Future<void> toggle(String task) async {
    if (prefs!.getString('tickDate') != key(today())) ticked.clear();
    HapticFeedback.mediumImpact();
    ticked.contains(task) ? ticked.remove(task) : ticked.add(task);
    await update();
  }

  Future<void> applyWallpaper() async {
    final reward = rewards[(done.length - 1) % rewards.length];
    try {
      final bytes = await drawWallpaper(reward[0], reward[1]);
      await channel.invokeMethod('setLock', bytes);
      await prefs!.setString('applied', key(today()));
      show('Day complete. New lock screen wallpaper applied.');
    } catch (e) {
      show('Could not set wallpaper: $e');
    }
  }

  Future<Uint8List> drawWallpaper(String name, String line) async {
    final size = ui.PlatformDispatcher.instance.views.first.physicalSize;
    final w = size.width, h = size.height;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final area = Rect.fromLTWH(0, 0, w, h);
    canvas.drawRect(area, Paint()..color = Colors.black);
    try {
      final data = await rootBundle.load('assets/$name.jpg');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      final image = (await codec.getNextFrame()).image;
      paintImage(canvas: canvas, rect: area, image: image, fit: BoxFit.cover);
    } catch (_) {}
    final text = TextPainter(
      text: TextSpan(
        text: line,
        style: TextStyle(
          color: gold,
          fontSize: w * 0.07,
          fontWeight: FontWeight.w600,
          shadows: const [Shadow(blurRadius: 12, color: Colors.black)],
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(minWidth: w * 0.9, maxWidth: w * 0.9);
    text.paint(canvas, Offset(w * 0.05, h * 0.72));
    final result = await recorder.endRecording().toImage(w.round(), h.round());
    final png = await result.toByteData(format: ui.ImageByteFormat.png);
    return png!.buffer.asUint8List();
  }

  void show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> addTask() async {
    var name = '';
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('New task'),
        content: TextField(autofocus: true, onChanged: (v) => name = v),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, name.trim()),
              child: const Text('Add')),
        ],
      ),
    );
    if (result == null || result.isEmpty || tasks.contains(result)) return;
    tasks.add(result);
    await update();
  }

  @override
  Widget build(BuildContext context) {
    if (prefs == null) return const Scaffold();
    final start = DateTime.parse('${prefs!.getString('start')}T00:00:00Z');
    final now = today();
    var missed = 0, run = 0, best = 0;
    for (var d = start; !d.isAfter(now); d = d.add(const Duration(days: 1))) {
      if (done.contains(key(d))) {
        run++;
        if (run > best) best = run;
      } else if (d != now) {
        missed++;
        run = 0;
      }
    }
    return Scaffold(
      appBar: AppBar(
          title: const Text('My routine'), backgroundColor: Colors.black),
      floatingActionButton: FloatingActionButton(
          onPressed: addTask, child: const Icon(Icons.add)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        LinearProgressIndicator(
            value: tasks.isEmpty
                ? 0
                : tasks.where(ticked.contains).length / tasks.length),
        const SizedBox(height: 8),
        for (final t in tasks)
          CheckboxListTile(
            title: Text(t),
            value: ticked.contains(t),
            onChanged: (_) => toggle(t),
            secondary: IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                tasks.remove(t);
                ticked.remove(t);
                await update();
              },
            ),
          ),
        const SizedBox(height: 16),
        Text(
            'Completed: ${done.length}    Not completed: $missed\n'
            'Current streak: $run    Best: $best',
            style: const TextStyle(color: gold, fontSize: 16, height: 1.8)),
        const SizedBox(height: 16),
        GridView.count(
          crossAxisCount: 6,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 4,
          crossAxisSpacing: 4,
          children: [
            for (var i = 0; i < 30; i++)
              Container(
                decoration: BoxDecoration(
                  color: i < (done.length == 0 ? 0 : (done.length - 1) % 30 + 1)
                      ? gold
                      : Colors.white12,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
          ],
        ),
        const SizedBox(height: 80),
      ]),
    );
  }
}

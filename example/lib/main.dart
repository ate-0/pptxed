import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:pptxed/pptxed.dart';

void main() => runApp(const Example());

/// Plays the presentation that comes with the example, over and over.
class Example extends StatefulWidget {
  const Example({super.key});

  @override
  State<Example> createState() => _ExampleState();
}

class _ExampleState extends State<Example> {
  SlidePlayer? _player;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // A file on the device: await SlidePlayer.open(path).
    final file = await rootBundle.load('assets/show.pptx');
    final deck = parsePptx(Uint8List.sublistView(file));
    if (mounted) setState(() => _player = SlidePlayer(deck));
  }

  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WidgetsApp(
    color: const Color(0xFF1E5BD8),
    debugShowCheckedModeBanner: false,
    builder: (context, _) => switch (_player) {
      final player? => SlideShowView(
        player: player,
        onEnd: () => player.show(0),
      ),
      null => const SizedBox(),
    },
  );
}

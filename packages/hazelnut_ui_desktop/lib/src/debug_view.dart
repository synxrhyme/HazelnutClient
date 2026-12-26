import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/frame_log.dart';
import 'package:hazelnut_ui_desktop/src/chat_list.dart';
import 'package:hazelnut_ui_desktop/src/desktop_session.dart';
import 'package:hazelnut_ui_desktop/src/palette.dart';
import 'package:hazelnut_ui_desktop/src/widgets.dart';

class DebugView extends ConsumerStatefulWidget {
  const DebugView({super.key, required this.compact});

  /// Ohne Inhaltsspalte, für schmale Fenster.
  final bool compact;

  @override
  ConsumerState<DebugView> createState() => _DebugViewState();
}

class _DebugViewState extends ConsumerState<DebugView> {
  bool _showPings = false;
  Frame? _selected;

  static String _time(DateTime t) => [t.hour, t.minute, t.second].map((n) => "$n".padLeft(2, "0")).join(":");

  Widget _cells(List<String> texts, TextStyle style) => Row(
    children: [
      for (final (i, flex) in const [20, 22, 44, 14].indexed)
        Expanded(flex: flex, child: Text(texts[i], maxLines: 1, overflow: TextOverflow.ellipsis, style: style)),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final session = ref.read(sessionProvider);
    final small = TextButton.styleFrom(
      minimumSize: const Size(0, 32),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      textStyle: const TextStyle(fontFamily: "Manrope", fontSize: 12, fontWeight: FontWeight.w600),
    );

    return Column(
      children: [
        Container(
          height: 44,
          padding: const EdgeInsets.only(left: 14, right: 10),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
          child: Row(
            children: [
              const Text("Debug-Ansicht", style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(width: 20),
              Expanded(child: widget.compact ? const SizedBox() : ConnectionLabel(session: session)),
              TextButton(
                style: small,
                onPressed: () => setState(() => _showPings = !_showPings),
                child: Text(_showPings ? "Pings ausblenden" : "Pings einblenden"),
              ),
              TextButton(
                style: small,
                onPressed: () {
                  session.frames.clear();
                  setState(() => _selected = null);
                },
                child: const Text("Leeren"),
              ),
              IconButton(
                tooltip: "Debug-Ansicht schließen",
                icon: const Icon(Icons.close_rounded, size: 16),
                onPressed: () => session.debugOpen.value = false,
              ),
            ],
          ),
        ),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  children: [
                    Container(
                      height: 28,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
                      child: _cells(const ["Zeit", "Richtung", "Header", "Bytes"], monoFont.copyWith(color: p.muted)),
                    ),
                    Expanded(
                      child: ListenableBuilder(
                        listenable: session.frames,
                        builder: (context, _) {
                          final frames = [for (final f in session.frames.frames.reversed) if (_showPings || !f.isPing) f];
                          return ListView.builder(
                            itemCount: frames.length,
                            itemExtent: 28,
                            itemBuilder: (context, i) {
                              final f = frames[i];
                              return DecoratedBox(
                                position: DecorationPosition.foreground,
                                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
                                child: HoverRow(
                                  height: 28,
                                  radius: 0,
                                  padding: const EdgeInsets.symmetric(horizontal: 14),
                                  selected: identical(f, _selected),
                                  onTap: () => setState(() => _selected = f),
                                  child: _cells(
                                    [_time(f.time), f.sent ? "gesendet" : "empfangen", f.header, "${f.bytes}"],
                                    monoFont.copyWith(color: p.text),
                                  ),
                                ),
                              );
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
              if (!widget.compact)
                Expanded(
                  flex: 2,
                  child: Container(
                    decoration: BoxDecoration(color: p.bg, border: Border(left: BorderSide(color: p.line))),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                      child: SelectableText(
                        _selected == null
                            ? "Wähle links einen Eintrag aus."
                            : const JsonEncoder.withIndent("  ").convert(_selected!.body),
                        style: monoFont.copyWith(color: p.text, height: 1.6),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

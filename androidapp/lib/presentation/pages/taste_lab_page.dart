import 'package:flutter/material.dart';

import 'package:ascent_core/core/constants/app_constants.dart';
import 'package:ascent_core/presentation/taste_lab.dart';

import '../shell_state.dart';
import '../widgets/track_tile.dart';

class TasteLabPage extends StatelessWidget {
  const TasteLabPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        scrolledUnderElevation: 0,
        title: const SizedBox.shrink(),
      ),
      body: TasteLabSurface(
        padding: EdgeInsets.fromLTRB(16, 0, 16, bottomInset(context)),
        trackBuilder: (context, track, queue, index) => TrackTile(
          track: track,
          queue: queue,
          source: 'taste-lab',
        ),
      ),
    );
  }
}

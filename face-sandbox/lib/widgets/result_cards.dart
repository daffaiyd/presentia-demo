import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../services/face_recognition.dart';
import 'common.dart';

String apiReasonText(ApiVerifyResult r) {
  final reason = r.reason;
  if (reason == null || reason.isEmpty) return 'Wajah tidak cocok dengan data terdaftar.';
  if (reason == 'SKOR_DI_BAWAH_AMBANG') {
    return 'Skor di bawah ambang (${r.score.toStringAsFixed(4)} < ${r.threshold.toStringAsFixed(2)}).';
  }
  if (reason == 'MARGIN_TERLALU_TIPIS') {
    return 'Selisih margin terhadap kandidat ke-2 terlalu tipis (${r.margin.toStringAsFixed(4)} < ${r.requiredMargin.toStringAsFixed(2)}).';
  }
  if (reason.startsWith('LEBIH_MIRIP_')) {
    final other = reason.substring('LEBIH_MIRIP_'.length).toLowerCase();
    return 'Skor tertinggi justru cocok ke $other (${r.bestScore.toStringAsFixed(4)}).';
  }
  return reason;
}

class LocalResultCard extends StatelessWidget {
  final MatchBreakdown breakdown;
  final double threshold;
  final bool matched;

  const LocalResultCard({
    super.key,
    required this.breakdown,
    required this.threshold,
    required this.matched,
  });

  @override
  Widget build(BuildContext context) {
    return AppCard(
      borderColor: matched ? AppColors.primaryLine : AppColors.redLine,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('Hasil Pencocokan (Lokal)', style: T.title),
          const Spacer(),
          Pill(
            matched ? 'Cocok' : 'Tidak cocok',
            tone: matched ? Tone.success : Tone.danger,
            icon: matched ? Icons.check_circle_outline_rounded : Icons.cancel_outlined,
          ),
        ]),
        const SizedBox(height: 8),
        KV(
          'Skor kosinus terbaik',
          breakdown.bestScore.toStringAsFixed(4),
          valueColor: matched ? AppColors.primary : AppColors.red,
        ),
        KV('Ambang aktif', threshold.toStringAsFixed(2)),
        KV('Skor terhadap rata-rata', breakdown.meanScore.toStringAsFixed(4)),
        for (var i = 0; i < breakdown.sampleScores.length; i++)
          KV('Skor sampel ${i + 1}', breakdown.sampleScores[i].toStringAsFixed(4)),
      ]),
    );
  }
}

class ApiResultCard extends StatelessWidget {
  final ApiVerifyResult result;

  const ApiResultCard({super.key, required this.result});

  @override
  Widget build(BuildContext context) {
    final ok = result.matched;
    return AppCard(
      borderColor: ok ? AppColors.primaryLine : AppColors.redLine,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text('Hasil Verifikasi (Web API)', style: T.title),
          const Spacer(),
          Pill(
            ok ? 'VALID' : 'DITOLAK',
            tone: ok ? Tone.success : Tone.danger,
            icon: ok ? Icons.check_circle_outline_rounded : Icons.cancel_outlined,
          ),
        ]),
        const SizedBox(height: 8),
        KV(
          'Skor kosinus pengguna',
          result.targetScore.toStringAsFixed(4),
          valueColor: ok ? AppColors.primary : AppColors.red,
        ),
        KV('Ambang aktif', result.threshold.toStringAsFixed(2)),
        if (result.bestMatch != null)
          KV('Peringkat 1', '${result.bestMatch} (${result.bestScore.toStringAsFixed(4)})'),
        if (result.secondMatch != null)
          KV('Peringkat 2', '${result.secondMatch} (${result.secondScore.toStringAsFixed(4)})'),
        if (result.requiredMargin > 0)
          KV(
            'Selisih margin (min ${result.requiredMargin.toStringAsFixed(2)})',
            result.margin.toStringAsFixed(4),
            valueColor: result.margin >= result.requiredMargin ? AppColors.primary : AppColors.amber,
          ),
        if (result.latencyMs != null) KV('Waktu proses server', '${result.latencyMs} ms'),
        if (!ok && result.reason != null) ...[
          const SizedBox(height: 8),
          InfoBanner(apiReasonText(result), tone: Tone.warning, icon: Icons.info_outline_rounded),
        ],
      ]),
    );
  }
}

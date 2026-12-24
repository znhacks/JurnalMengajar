/// Deskripsi dan keunggulan paket yang ditampilkan di aplikasi.
/// Disamakan dengan `display_features` pada tabel `plans` di web panel.
class PlanBenefits {
  final String label;
  final String tagline;
  final List<String> features;

  const PlanBenefits({
    required this.label,
    required this.tagline,
    required this.features,
  });
}

const Map<String, PlanBenefits> kPlanBenefits = {
  'free': PlanBenefits(
    label: 'FREE PLAN',
    tagline:
        'Paket gratis untuk sekolah kecil yang baru memulai digitalisasi jurnal mengajar.',
    features: [
      '1 sekolah terdaftar',
      'Hingga 30 guru',
      '1 admin sekolah',
      'Jurnal mengajar, presensi & monitoring kelas',
      'Kode aktivasi paket Gratis',
    ],
  ),
  'pro': PlanBenefits(
    label: 'PRO PLAN',
    tagline:
        'Paket terbaik untuk sekolah menengah dengan dukungan multi-sekolah dan ekspor data jurnal.',
    features: [
      'Hingga 2 sekolah',
      'Hingga 50 guru',
      '2 admin sekolah',
      'Jurnal mengajar, presensi & monitoring kelas',
      'Ekspor data jurnal (CSV/Excel)',
      'Kode aktivasi Gratis & Pro',
    ],
  ),
  'ultra': PlanBenefits(
    label: 'ULTRA PLAN',
    tagline:
        'Solusi lengkap untuk grup sekolah dengan kapasitas guru besar dan kontrol multi-sekolah.',
    features: [
      'Hingga 10 sekolah',
      'Hingga 150 guru',
      '10 admin sekolah',
      'Jurnal mengajar, presensi & monitoring kelas',
      'Ekspor data jurnal (CSV/Excel)',
      'Kode aktivasi tanpa batas',
    ],
  ),
  'enterprise': PlanBenefits(
    label: 'ENTERPRISE PLAN',
    tagline:
        'Solusi khusus untuk jaringan sekolah besar dengan kapasitas dan lisensi yang dapat disesuaikan.',
    features: [
      'Sekolah tanpa batas',
      'Kapasitas guru kustom',
      'Admin sekolah tanpa batas',
      'Jurnal mengajar, presensi & monitoring kelas',
      'Ekspor data jurnal lengkap (CSV/Excel)',
      'Kode aktivasi kustom & lisensi khusus',
    ],
  ),
};

PlanBenefits planBenefitsFor(String plan) {
  final key = plan.trim().toLowerCase();
  return kPlanBenefits[key] ?? kPlanBenefits['free']!;
}

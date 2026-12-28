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
      'Hingga 30 guru',
      'Dashboard web: 1 kode aktivasi sekolah (paket Gratis)',
      'Aplikasi (mobile & web): jurnal mengajar, presensi, jadwal, data guru/siswa/kelas & mode offline',
      'Approval jurnal, monitoring kelas, statistik guru, cuti, surat peringatan & hari libur',
      'Ekspor PDF & Excel dari aplikasi + QR validasi dokumen',
    ],
  ),
  'pro': PlanBenefits(
    label: 'PRO PLAN',
    tagline:
        'Paket terbaik untuk sekolah menengah dengan dukungan multi-sekolah dan ekspor data jurnal.',
    features: [
      'Hingga 50 guru',
      'Dashboard web: hingga 2 kode aktivasi sekolah (Gratis & Pro)',
      'Aplikasi (mobile & web): jurnal mengajar, presensi, jadwal, data guru/siswa/kelas & mode offline',
      'Approval jurnal, monitoring kelas, statistik guru, cuti, surat peringatan & hari libur',
      'Ekspor PDF & Excel dari aplikasi + QR validasi dokumen',
      'Dashboard web: ekspor data jurnal CSV/Excel',
    ],
  ),
  'ultra': PlanBenefits(
    label: 'ULTRA PLAN',
    tagline:
        'Solusi lengkap untuk grup sekolah dengan kapasitas guru besar dan kontrol multi-sekolah.',
    features: [
      'Hingga 150 guru',
      'Dashboard web: hingga 10 kode aktivasi sekolah (Gratis, Pro & Ultra)',
      'Aplikasi (mobile & web): jurnal mengajar, presensi, jadwal, data guru/siswa/kelas & mode offline',
      'Approval jurnal, monitoring kelas, statistik guru, cuti, surat peringatan & hari libur',
      'Ekspor PDF & Excel dari aplikasi + QR validasi dokumen',
      'Dashboard web: ekspor data jurnal CSV/Excel',
    ],
  ),
  'enterprise': PlanBenefits(
    label: 'ENTERPRISE PLAN',
    tagline:
        'Solusi khusus untuk jaringan sekolah besar dengan kapasitas dan lisensi yang dapat disesuaikan.',
    features: [
      'Kapasitas guru kustom (default 999 guru)',
      'Dashboard web: kode aktivasi tanpa batas (Gratis, Pro, Ultra & Enterprise) & lisensi khusus',
      'Aplikasi (mobile & web): jurnal mengajar, presensi, jadwal, data guru/siswa/kelas & mode offline',
      'Approval jurnal, monitoring kelas, statistik guru, cuti, surat peringatan & hari libur',
      'Ekspor PDF & Excel dari aplikasi + QR validasi dokumen',
      'Dashboard web: ekspor data jurnal CSV/Excel',
    ],
  ),
};

PlanBenefits planBenefitsFor(String plan) {
  final key = plan.trim().toLowerCase();
  return kPlanBenefits[key] ?? kPlanBenefits['free']!;
}

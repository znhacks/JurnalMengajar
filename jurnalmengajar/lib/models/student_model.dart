import '../core/utils/helper.dart';

class StudentModel {
  final String id;
  final String classId;
  final String name;
  final String? nickname;
  final String? nis;
  final String? gender; // 'L' (Laki-laki) or 'P' (Perempuan)
  final String? parentPhoneNumber;
  final String? schoolId;
  final String status; // 'aktif', 'naik', 'tidak_naik', 'lulus', 'pindah', 'tetap'
  final String? enrollmentStatus; // Status specifically in the context of the queried class

  StudentModel({
    required this.id,
    required this.classId,
    required this.name,
    this.nickname,
    this.nis,
    this.gender,
    this.parentPhoneNumber,
    this.schoolId,
    this.status = 'aktif',
    this.enrollmentStatus,
  });

  /// Nama lengkap diikuti nama panggilan dalam tanda kurung bila diisi.
  String get displayName {
    final fullName = name.trim();
    final nick = nickname?.trim() ?? '';
    if (nick.isEmpty) return fullName;
    return '$fullName ($nick)';
  }

  factory StudentModel.fromJson(Map<String, dynamic> json) {
    final rawNickname = json['nickname']?.toString().trim();
    return StudentModel(
      id: json['id']?.toString() ?? '',
      classId: json['class_id']?.toString() ?? json['classId']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      nickname: (rawNickname == null || rawNickname.isEmpty) ? null : rawNickname,
      nis: json['nis']?.toString(),
      gender: json['gender']?.toString(),
      parentPhoneNumber: json['parent_phone_number']?.toString() ?? json['parent_phone']?.toString() ?? json['parentPhoneNumber']?.toString(),
      schoolId: AppHelper.parseSingleCleanSchoolId(json['school_id']),
      status: json['status']?.toString() ?? 'aktif',
      enrollmentStatus: json['enrollment_status']?.toString() ?? json['history_status']?.toString(),
    );
  }


  Map<String, dynamic> toJson() {
    final map = <String, dynamic>{
      'class_id': classId,
      'name': name,
      'status': status,
    };
    if (id.isNotEmpty) {
      map['id'] = id;
    }
    if (nickname != null && nickname!.trim().isNotEmpty) {
      map['nickname'] = nickname!.trim();
    }
    if (nis != null) {
      map['nis'] = nis;
    }
    if (gender != null) {
      map['gender'] = gender;
    }
    if (parentPhoneNumber != null) {
      map['parent_phone_number'] = parentPhoneNumber;
    }
    if (schoolId != null && schoolId!.isNotEmpty) {
      map['school_id'] = schoolId;
    }
    return map;
  }

  StudentModel copyWith({
    String? id,
    String? classId,
    String? name,
    String? nickname,
    String? nis,
    String? gender,
    String? parentPhoneNumber,
    String? schoolId,
    String? status,
    String? enrollmentStatus,
  }) {
    return StudentModel(
      id: id ?? this.id,
      classId: classId ?? this.classId,
      name: name ?? this.name,
      nickname: nickname ?? this.nickname,
      nis: nis ?? this.nis,
      gender: gender ?? this.gender,
      parentPhoneNumber: parentPhoneNumber ?? this.parentPhoneNumber,
      schoolId: schoolId ?? this.schoolId,
      status: status ?? this.status,
      enrollmentStatus: enrollmentStatus ?? this.enrollmentStatus,
    );
  }
}

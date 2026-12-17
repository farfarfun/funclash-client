import 'package:flutter/material.dart';

abstract final class AppRadius {
  static const pill = BorderRadius.all(Radius.circular(1000));
  static const small = BorderRadius.all(Radius.circular(10));
  static const card = BorderRadius.all(Radius.circular(20));
  static const surface = BorderRadius.all(Radius.circular(24));
  static const control = BorderRadius.all(Radius.circular(16));
}

abstract final class AppShape {
  static const pill = RoundedSuperellipseBorder(borderRadius: AppRadius.pill);
  static const small = RoundedSuperellipseBorder(borderRadius: AppRadius.small);
  static const card = RoundedSuperellipseBorder(borderRadius: AppRadius.card);
  static const surface = RoundedSuperellipseBorder(
    borderRadius: AppRadius.surface,
  );
  static const control = RoundedSuperellipseBorder(
    borderRadius: AppRadius.control,
  );
}

import 'package:flutter/material.dart';

abstract final class AppRadius {
  static const surface = BorderRadius.all(Radius.circular(24));
  static const control = BorderRadius.all(Radius.circular(16));
}

abstract final class AppShape {
  static const surface = RoundedSuperellipseBorder(
    borderRadius: AppRadius.surface,
  );
  static const control = RoundedSuperellipseBorder(
    borderRadius: AppRadius.control,
  );
}

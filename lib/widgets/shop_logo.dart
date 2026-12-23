import 'dart:convert';

import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../core/theme/app_text_styles.dart';
import '../models/shop_info.dart';

/// The shop's round logo, or its first letter when it has none.
class ShopLogo extends StatelessWidget {
  final ShopInfo shop;
  final double radius;

  const ShopLogo({super.key, required this.shop, this.radius = 20});

  @override
  Widget build(BuildContext context) {
    ImageProvider? image;
    if (shop.logo.isNotEmpty) {
      try {
        image = MemoryImage(base64Decode(shop.logo));
      } on FormatException {
        image = null; // a damaged logo: show the letter
      }
    }
    final String name = shop.name.trim();
    return CircleAvatar(
      radius: radius,
      backgroundColor: AppColors.primaryLight,
      foregroundImage: image,
      onForegroundImageError: image == null ? null : (_, _) {},
      child: Text(
        name.isEmpty ? '?' : name.characters.first.toUpperCase(),
        style: AppTextStyles.bodyBold.copyWith(
          color: AppColors.primary,
          fontSize: radius * 0.8,
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

/// Presentation for the built-in categories. IDs keep icons stable if names
/// change; custom categories use the generic fallback.
IconData categoryIcon(String? categoryId) => switch (categoryId) {
  'category:food' => Icons.restaurant_outlined,
  'category:housing' => Icons.home_outlined,
  'category:transport' => Icons.directions_car_outlined,
  'category:utilities' => Icons.lightbulb_outline,
  'category:airtime' => Icons.wifi_outlined,
  'category:health' => Icons.medical_services_outlined,
  'category:education' => Icons.school_outlined,
  'category:family' => Icons.family_restroom_outlined,
  'category:shopping' => Icons.shopping_bag_outlined,
  'category:entertainment' => Icons.movie_outlined,
  'category:salary' => Icons.payments_outlined,
  'category:business' => Icons.storefront_outlined,
  'category:gift_received' => Icons.card_giftcard_outlined,
  'category:fees' => Icons.receipt_long_outlined,
  _ => Icons.category_outlined,
};

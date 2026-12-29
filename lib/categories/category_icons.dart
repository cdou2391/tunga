import 'package:flutter/material.dart';

import 'category_keys.dart';

/// A fixed collection uses named keys rather than platform icon code points.
const categoryIcons = <String, (String, IconData)>{
  'category': ('General', Icons.category_outlined),
  'food': ('Food', Icons.restaurant_outlined),
  'groceries': ('Groceries', Icons.shopping_cart_outlined),
  'housing': ('Home', Icons.home_outlined),
  'transport': ('Transport', Icons.directions_car_outlined),
  'utilities': ('Utilities', Icons.lightbulb_outline),
  'electricity': ('Electricity', Icons.bolt_outlined),
  'water': ('Water', Icons.water_drop_outlined),
  'airtime': ('Internet', Icons.wifi_outlined),
  'health': ('Health', Icons.medical_services_outlined),
  'education': ('Education', Icons.school_outlined),
  'family': ('Family', Icons.family_restroom_outlined),
  'shopping': ('Shopping', Icons.shopping_bag_outlined),
  'entertainment': ('Entertainment', Icons.movie_outlined),
  'salary': ('Income', Icons.payments_outlined),
  'business': ('Business', Icons.storefront_outlined),
  'gift': ('Gift', Icons.card_giftcard_outlined),
  'fees': ('Receipt', Icons.receipt_long_outlined),
  'travel': ('Travel', Icons.flight_outlined),
  'fitness': ('Fitness', Icons.fitness_center_outlined),
  'pets': ('Pets', Icons.pets_outlined),
  'savings': ('Savings', Icons.savings_outlined),
  'subscriptions': ('Subscriptions', Icons.subscriptions_outlined),
  'bills': ('Bills', Icons.request_quote_outlined),
  'software': ('Software', Icons.apps_outlined),
  'loan': ('Loan', Icons.account_balance_outlined),
  'taxes': ('Taxes', Icons.request_page_outlined),
};

IconData categoryIcon(String? categoryId, {String? iconKey}) =>
    (categoryIcons[iconKey ?? defaultCategoryIconKey(categoryId)] ??
            categoryIcons['category']!)
        .$2;

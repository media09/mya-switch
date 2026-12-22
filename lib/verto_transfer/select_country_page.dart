import 'package:flutter/material.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:shimmer/shimmer.dart';
import 'package:country_flags/country_flags.dart';
import 'enter_amount_page.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class SelectCountryPage extends StatefulWidget {
  const SelectCountryPage({Key? key}) : super(key: key);

  @override
  State<SelectCountryPage> createState() => _SelectCountryPageState();
}

class _SelectCountryPageState extends State<SelectCountryPage> {
  List<Map<String, String>> countries = [];
  List<Map<String, String>> filteredCountries = [];
  bool isLoading = true;
  String? _loadError;
  String? selectedCountry;
  Map<String, String>? selectedCountryData;

  @override
  void initState() {
    super.initState();
    _fetchCountries();
  }

Future<void> _fetchCountries() async {
  if (mounted) setState(() { isLoading = true; _loadError = null; });
  try {
    final snapshot = await FirebaseFirestore.instance
        .collection('countries')
        .where('is_active', isEqualTo: true)
        .orderBy('name')
        .get();

    final loaded = snapshot.docs.map((doc) {
      final data = doc.data();
      return {
        "name": (data['name'] ?? '').toString().trim(),
        "code": (data['code'] ?? '').toString().trim().toUpperCase(),
        "currency": (data['currency'] ?? '').toString().trim().toUpperCase(),
      };
    }).where((country) =>
        country["name"]!.isNotEmpty &&
        RegExp(r'^[A-Z]{2}$').hasMatch(country["code"]!) &&
        country["currency"]!.isNotEmpty).toList();

    if (!mounted) return;
    setState(() {
      countries = loaded;
      filteredCountries = loaded;
      isLoading = false;
      _loadError = loaded.isEmpty ? "no_destination_countries_available" : null;
    });
  } catch (e) {
    debugPrint("Verto country list load failed: $e");
    if (!mounted) return;
    setState(() {
      isLoading = false;
      _loadError = "unable_to_load_destination_countries";
    });
  }
}

  void _filterCountries(String query) {
    final normalized = query.trim().toLowerCase();
    setState(() {
      filteredCountries = countries
          .where((country) =>
              country["name"]!.toLowerCase().contains(normalized))
          .toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    const darkBg = Color(0xFF0F0F10);
    const cardBg = Color(0xFF1E1E1F);
    const accent = Color(0xFFFF7A00);

    return Scaffold(
      backgroundColor: darkBg,
      appBar: AppBar(
        backgroundColor: darkBg,
        elevation: 0,
        title: const Text(
          'select_destination_country'.tr(),
          style: TextStyle(color: Colors.white),
        ),
        centerTitle: true,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Column(
          children: [
            TextField(
              onChanged: _filterCountries,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                hintText: 'search_country'.tr(),
                hintStyle: const TextStyle(color: Colors.white54),
                filled: true,
                fillColor: cardBg,
                prefixIcon: const Icon(Icons.search, color: Colors.white54),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 16),

            Expanded(
              child: isLoading
                  ? _buildShimmerList()
                  : _loadError != null
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(_loadError!.tr(), textAlign: TextAlign.center,
                                    style: const TextStyle(color: Colors.white70)),
                                const SizedBox(height: 16),
                                ElevatedButton(onPressed: _fetchCountries, child: Text('retry'.tr())),
                              ],
                            ),
                          ),
                        )
                      : ListView.builder(
                      physics: const BouncingScrollPhysics(),
                      itemCount: filteredCountries.length,
                      itemBuilder: (context, index) {
                        final country = filteredCountries[index];

                        final isSelected =
                            selectedCountry == country["name"];

                        return GestureDetector(
                          onTap: () {
                            setState(() {
                              selectedCountry = country["name"];
                              selectedCountryData = country;
                            });
                          },
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? accent.withOpacity(0.1)
                                  : cardBg,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isSelected
                                    ? accent
                                    : Colors.transparent,
                                width: 1.5,
                              ),
                            ),
                            child: Row(
                              children: [
                                CountryFlag.fromCountryCode(
                                  country["code"]!,
                                  height: 24,
                                  width: 32,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    country["name"]!,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
            ),

            SafeArea(
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: selectedCountry == null
                        ? Colors.grey[700]
                        : accent,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: selectedCountryData == null
                      ? null
                      : () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => EnterAmountPage(
                                countryName:
                                    selectedCountryData!["name"]!,
                                countryCode:
                                    selectedCountryData!["code"]!,
                                currencyCode:
                                    selectedCountryData!["currency"]!,
                              ),
                            ),
                          );
                        },
                  child: Text(
                    'continue'.tr(),
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShimmerList() {
    return ListView.builder(
      itemCount: 8,
      itemBuilder: (context, index) {
        return Shimmer.fromColors(
          baseColor: Colors.grey[800]!,
          highlightColor: Colors.grey[700]!,
          child: Container(
            margin: const EdgeInsets.only(bottom: 12),
            height: 60,
            decoration: BoxDecoration(
              color: Colors.grey[850],
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        );
      },
    );
  }
}
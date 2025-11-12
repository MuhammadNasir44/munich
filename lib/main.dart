import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

void main() {
  runApp(const CoffeeMusePilotApp());
}

class CoffeeMusePilotApp extends StatelessWidget {
  const CoffeeMusePilotApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'CoffeeMuse Pilot - Munich',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF5C4033),
          brightness: Brightness.dark,
        ),
        fontFamily: 'Helvetica',
        useMaterial3: true,
      ),
      home: const CoffeeSelectionScreen(),
    );
  }
}

enum CoffeeType {
  espresso,
  filter,
}

class CoffeeProfile {
  const CoffeeProfile({
    required this.id,
    required this.name,
    required this.description,
    required this.tastingNotes,
    required this.origin,
    required this.roaster,
    required this.type,
    this.recipe,
    this.imageUrl,
  });

  final String id;
  final String name;
  final String description;
  final List<String> tastingNotes;
  final String origin;
  final String roaster;
  final CoffeeType type;
  final String? recipe;
  final String? imageUrl;
}

class Pastry {
  const Pastry({
    required this.id,
    required this.name,
    required this.vendor,
    required this.price,
    required this.descriptors,
    this.imageUrl,
  });

  final String id;
  final String name;
  final String vendor;
  final double price;
  final List<String> descriptors;
  final String? imageUrl;
}

class PairingRecommendation {
  const PairingRecommendation({
    required this.pastry,
    required this.matchScore,
    required this.reason,
  });

  final Pastry pastry;
  final int matchScore;
  final String reason;
}

class PairingService {
  PairingService(this._pastries, {http.Client? httpClient})
      : _httpClient = httpClient ?? http.Client();

  final List<Pastry> _pastries;
  final http.Client _httpClient;

  static const String _apiKey =
      String.fromEnvironment('OPENAI_API_KEY', defaultValue: '');
  static const String _endpoint =
      String.fromEnvironment(
        'OPENAI_CHAT_COMPLETIONS_URL',
        defaultValue: 'https://api.openai.com/v1/chat/completions',
      );
  static const String _model =
      String.fromEnvironment('OPENAI_MODEL', defaultValue: 'gpt-4o-mini');

  Future<List<PairingRecommendation>> recommend(
    CoffeeProfile coffee, {
    int limit = 3,
  }) async {
    if (_apiKey.isEmpty) {
      return _ruleBasedRecommend(coffee, limit: limit);
    }

    try {
      final response = await _httpClient.post(
        Uri.parse(_endpoint),
        headers: <String, String>{
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $_apiKey',
        },
        body: jsonEncode({
          'model': _model,
          'temperature': 0.3,
          'messages': [
            {
              'role': 'system',
              'content':
                  'You are CoffeeMuse, an expert barista-pastry curator. Respond strictly with valid JSON.',
            },
            {
              'role': 'user',
              'content': _buildPrompt(coffee, limit),
            },
          ],
        }),
      );

      if (response.statusCode >= 300) {
        throw Exception('OpenAI request failed: ${response.statusCode}');
      }

      final decoded = jsonDecode(response.body) as Map<String, dynamic>;
      final choices = decoded['choices'] as List<dynamic>?;
      if (choices == null || choices.isEmpty) {
        throw Exception('OpenAI response missing choices');
      }

      final message = (choices.first as Map<String, dynamic>)['message']
          as Map<String, dynamic>?;
      final content = message?['content'] as String? ?? '';
      final parsed = _coerceJson(content);
      if (parsed == null) {
        throw Exception('Unable to parse GPT content into JSON.');
      }

      final pairingEntries = parsed['pairing'] as List<dynamic>?;
      if (pairingEntries == null || pairingEntries.isEmpty) {
        throw Exception('GPT response missing pairing array.');
      }

      final recommendations = pairingEntries
          .map((entry) =>
              _mapToRecommendation(coffee, Map<String, dynamic>.from(entry)))
          .whereType<PairingRecommendation>()
          .take(limit)
          .toList(growable: false);

      if (recommendations.isEmpty) {
        throw Exception('GPT response produced no usable recommendations.');
      }

      return recommendations;
    } catch (error, stackTrace) {
      debugPrint('PairingService GPT fallback triggered: $error');
      debugPrint('$stackTrace');
      return _ruleBasedRecommend(coffee, limit: limit);
    }
  }

  void dispose() {
    _httpClient.close();
  }

  String _buildPrompt(CoffeeProfile coffee, int limit) {
    final pastryLines = _pastries
        .map(
          (pastry) =>
              '- ${pastry.name} (${pastry.vendor}): ${pastry.descriptors.join(', ')}',
        )
        .join('\n');

    return '''
Coffee:
- name: ${coffee.name}
- type: ${coffee.type.name}
- tasting_notes: ${coffee.tastingNotes.join(', ')}
- origin: ${coffee.origin}
- roaster: ${coffee.roaster}
- description: ${coffee.description}

Pastries:
$pastryLines

Task: Recommend the best $limit pastries to accompany the coffee. Use only pastries provided.
Respond in JSON matching this schema:
{
  "coffee": "${coffee.name}",
  "pairing": [
    {
      "pastry": "<pastry name from list>",
      "matchScore": <integer 0-100>,
      "reason": "<one sentence explanation>"
    }
  ]
}
Keep explanations concise (max 2 short sentences).''';
  }

  Map<String, dynamic>? _coerceJson(String content) {
    final trimmed = content.trim();
    final start = trimmed.indexOf('{');
    final end = trimmed.lastIndexOf('}');
    if (start == -1 || end == -1 || end <= start) {
      return null;
    }
    final jsonSlice = trimmed.substring(start, end + 1);
    try {
      final parsed = jsonDecode(jsonSlice);
      return parsed is Map<String, dynamic> ? parsed : null;
    } catch (_) {
      return null;
    }
  }

  PairingRecommendation? _mapToRecommendation(
    CoffeeProfile coffee,
    Map<String, dynamic> data,
  ) {
    final pastryName = (data['pastry'] as String? ?? '').trim();
    if (pastryName.isEmpty) {
      return null;
    }

    final pastry = _findPastry(pastryName);
    final rawReason = (data['reason'] as String? ?? '').trim();
    final rawScore = data['matchScore'];

    int score;
    if (rawScore is int) {
      score = rawScore.clamp(0, 100);
    } else if (rawScore is num) {
      score = rawScore.round().clamp(0, 100);
    } else {
      score = 75;
    }

    final reason = rawReason.isEmpty
        ? '${pastry.name} offers a complementary pairing with ${coffee.name}.'
        : rawReason;

    return PairingRecommendation(
      pastry: pastry,
      matchScore: score,
      reason: reason,
    );
  }

  Pastry _findPastry(String rawName) {
    final exactMatch = _pastries
        .where((pastry) => pastry.name.toLowerCase() == rawName.toLowerCase())
        .toList();
    if (exactMatch.isNotEmpty) {
      return exactMatch.first;
    }

    final normalized =
        rawName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    for (final pastry in _pastries) {
      final pastryNormalized =
          pastry.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (normalized.contains(pastryNormalized) ||
          pastryNormalized.contains(normalized)) {
        return pastry;
      }
      final idNormalized = pastry.id.replaceAll('-', '');
      if (normalized.contains(idNormalized)) {
        return pastry;
      }
    }

    return _pastries.first;
  }

  List<PairingRecommendation> _ruleBasedRecommend(
    CoffeeProfile coffee, {
    required int limit,
  }) {
    final normalizedCoffeeNotes = _normalize(coffee.tastingNotes);
    final recommendations = _pastries.map((pastry) {
      final normalizedPastryNotes = _normalize(pastry.descriptors);
      double score = coffee.type == CoffeeType.espresso ? 45 : 40;

      for (final note in normalizedCoffeeNotes) {
        if (normalizedPastryNotes.contains(note)) {
          score += 22;
          continue;
        }
        final related = _affinities[note] ?? const <String>[];
        if (related.any(normalizedPastryNotes.contains)) {
          score += 14;
        }
      }

      if (coffee.type == CoffeeType.espresso &&
          normalizedPastryNotes.contains('rich')) {
        score += 6;
      }

      if (coffee.type == CoffeeType.filter &&
          normalizedPastryNotes.contains('delicate')) {
        score += 6;
      }

      score = min(score, 97);
      final matchScore = score.round();
      final reason = _fallbackReason(
        coffee,
        pastry,
        normalizedCoffeeNotes,
        normalizedPastryNotes,
        matchScore,
      );

      return PairingRecommendation(
        pastry: pastry,
        matchScore: matchScore,
        reason: reason,
      );
    }).toList()
      ..sort((a, b) => b.matchScore.compareTo(a.matchScore));

    return recommendations.take(limit).toList(growable: false);
  }

  Set<String> _normalize(List<String> terms) {
    return terms
        .map((term) => term.trim().toLowerCase())
        .where((term) => term.isNotEmpty)
        .map(_simplifyTerm)
        .toSet();
  }

  String _simplifyTerm(String input) {
    final replacements = <String, String>{
      'hazelnut': 'hazelnut',
      'hazelnuts': 'hazelnut',
      'orange': 'orange',
      'caramel': 'caramel',
      'chocolate': 'chocolate',
      'cocoa': 'chocolate',
      'currant': 'currant',
      'red currant': 'currant',
      'spice': 'spice',
      'cinnamon': 'cinnamon',
      'cardamom': 'cardamom',
      'berry': 'berry',
      'berries': 'berry',
      'cherries': 'cherry',
      'cherry': 'cherry',
      'fruit': 'fruit',
      'fruity': 'fruit',
      'floral': 'floral',
      'balanced': 'balanced',
      'light': 'delicate',
      'delicate': 'delicate',
      'butter': 'buttery',
      'buttery': 'buttery',
      'rich': 'rich',
      'sweet': 'sweet',
      'nut': 'nut',
      'nutty': 'nut',
      'almond': 'almond',
      'cardamom accent': 'cardamom',
      'scandinavian': 'spice',
      'spicy-sweet': 'spice',
    };

    for (final entry in replacements.entries) {
      if (input.contains(entry.key)) {
        return entry.value;
      }
    }
    return input;
  }

  String _fallbackReason(
    CoffeeProfile coffee,
    Pastry pastry,
    Set<String> coffeeNotes,
    Set<String> pastryNotes,
    int score,
  ) {
    final shared = coffeeNotes.intersection(pastryNotes);
    if (shared.isNotEmpty) {
      final note = shared.first;
      return '${pastry.name} mirrors the $note character in ${coffee.name}, making the pairing seamless.';
    }

    for (final note in coffeeNotes) {
      final related = _affinities[note] ?? const <String>[];
      final complement = related.firstWhere(
        (element) => pastryNotes.contains(element),
        orElse: () => '',
      );
      if (complement.isNotEmpty) {
        return '${pastry.name} adds ${complement.replaceFirst('-', ' ')} to play off the ${note.replaceFirst('-', ' ')} notes in ${coffee.name}.';
      }
    }

    return '${pastry.name} brings textural contrast that keeps the ${coffee.name} experience interesting (match score $score).';
  }

  static const Map<String, List<String>> _affinities = {
    'chocolate': ['cocoa', 'nut', 'hazelnut', 'almond', 'caramel'],
    'caramel': ['brown sugar', 'toffee', 'cinnamon'],
    'orange': ['citrus', 'spice'],
    'hazelnut': ['nut', 'almond', 'chocolate'],
    'fruit': ['berry', 'citrus', 'cherry'],
    'berry': ['fruit', 'cherry', 'currant'],
    'cherry': ['berry', 'fruit'],
    'currant': ['berry', 'fruit'],
    'spice': ['cinnamon', 'cardamom'],
    'cinnamon': ['cardamom', 'spice', 'caramel'],
    'cardamom': ['cinnamon', 'spice'],
    'buttery': ['laminated', 'rich', 'croissant'],
    'floral': ['delicate', 'citrus'],
  };
}

final List<Pastry> _pastryMenu = [
  const Pastry(
    id: 'banana-bread',
    name: 'Banana Bread',
    vendor: 'Coffee Twins',
    price: 3.60,
    descriptors: [
      'banana',
      'nutty',
      'dense',
      'lower sugar',
      'comfort'
    ],
  ),
  const Pastry(
    id: 'croissant',
    name: 'Croissant',
    vendor: 'Coffee Twins',
    price: 2.30,
    descriptors: ['buttery', 'laminated', 'light', 'delicate'],
  ),
  const Pastry(
    id: 'franzbroetchen',
    name: 'Franzbrötchen',
    vendor: 'Coffee Twins',
    price: 2.60,
    descriptors: ['cinnamon', 'caramel', 'buttery', 'sweet'],
  ),
  const Pastry(
    id: 'pain-au-chocolat',
    name: 'Pain au Chocolat',
    vendor: 'Coffee Twins',
    price: 2.60,
    descriptors: ['chocolate', 'rich', 'buttery', 'laminated'],
  ),
  const Pastry(
    id: 'zimtknoten',
    name: 'Zimtknoten',
    vendor: 'Bageri',
    price: 3.70,
    descriptors: ['cinnamon', 'cardamom accent', 'sweet', 'yeasted'],
  ),
  const Pastry(
    id: 'kardamomknoten',
    name: 'Kardamomknoten',
    vendor: 'Bageri',
    price: 3.90,
    descriptors: ['cardamom', 'spicy-sweet', 'yeasted', 'scandinavian'],
  ),
];

final List<CoffeeProfile> _coffeeMenu = [
  const CoffeeProfile(
    id: 'sweetspot-standard',
    name: 'Sweetspot Standard',
    description:
        'House espresso blend roasted by Johannes Bayer. Balanced caramel and chocolate with soft citrus lift.',
    tastingNotes: [
      'caramel',
      'chocolate',
      'orange',
      'hazelnut',
      'balanced',
    ],
    origin: 'Antioquia, Colombia (nine smallholder farms)',
    roaster: 'Johannes Bayer',
    type: CoffeeType.espresso,
    recipe: 'Espresso 17g in / 47g out in 26s · V60 15g / 250g in 3:00',
  ),
  const CoffeeProfile(
    id: 'bluebird-kenya',
    name: 'Bluebird Kenya Mamuto AA',
    description:
        'Rotating guest espresso. Juicy, high-acidity profile with layered red fruit sweetness.',
    tastingNotes: [
      'red currant',
      'cherry',
      'berry',
      'fruit',
      'floral',
    ],
    origin: 'Kirinyaga, Kenya (Mamuto Estate, washed SL28)',
    roaster: 'Sweet Spot Coffee Roasters',
    type: CoffeeType.espresso,
    recipe: 'Espresso friendly; also shines as Americano, flat white, cortado.',
  ),
  const CoffeeProfile(
    id: 'filter-nordic-wash',
    name: 'Nordic Light Filter',
    description:
        'Clean and crisp filter roast highlighting stone fruit and citrus. Inspired by the Sweet Spot filter lineup.',
    tastingNotes: [
      'citrus',
      'peach',
      'floral',
      'delicate',
    ],
    origin: 'Various small lots curated by Sweet Spot',
    roaster: 'Sweet Spot Coffee Roasters',
    type: CoffeeType.filter,
    recipe: 'V60 15g coffee · 250g water · 2:50 total brew.',
  ),
  const CoffeeProfile(
    id: 'filter-cocoa-balance',
    name: 'Cocoa Balance Filter',
    description:
        'Medium roast filter with chocolate biscuit sweetness and soft spice finish.',
    tastingNotes: [
      'chocolate',
      'caramel',
      'spice',
      'balanced',
    ],
    origin: 'Latin America seasonal lots',
    roaster: 'Sweet Spot Coffee Roasters',
    type: CoffeeType.filter,
    recipe: 'Batch brew friendly · 60g per liter.',
  ),
];

class CoffeeSelectionScreen extends StatelessWidget {
  const CoffeeSelectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final espressoCoffees = _coffeeMenu
        .where((profile) => profile.type == CoffeeType.espresso)
        .toList(growable: false);
    final filterCoffees = _coffeeMenu
        .where((profile) => profile.type == CoffeeType.filter)
        .toList(growable: false);

    return Scaffold(
      appBar: AppBar(
        title: const Text('CoffeeMuse x Sweet Spot'),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 16),
            child: Center(
              child: Text(
                'Pilot · Munich',
                style: TextStyle(
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.5,
                ),
              ),
            ),
          )
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth > 800;
          final horizontalPadding = isDesktop ? 24.0 : 16.0;
          
          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: isDesktop ? 1200 : double.infinity,
              ),
              child: ListView(
                padding: EdgeInsets.symmetric(
                  horizontal: horizontalPadding,
                  vertical: 8,
                ),
                children: [
                  _SectionHeader(
                    icon: Icons.coffee,
                    title: 'Espresso Bar',
                    subtitle: 'Select a beverage to preview pastry pairings.',
                  ),
                  ...espressoCoffees.map(
                    (coffee) => CoffeeCard(coffee: coffee),
                  ),
                  const SizedBox(height: 24),
                  _SectionHeader(
                    icon: Icons.filter_alt,
                    title: 'Filter Bar',
                    subtitle: 'Pairings adapt to Sweet Spot\'s filter lineup.',
                  ),
                  ...filterCoffees.map(
                    (coffee) => CoffeeCard(coffee: coffee),
                  ),
                  const SizedBox(height: 24),
                  Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: isDesktop ? 0 : 8,
                    ),
                    child: Text(
                      'Pastry vendors: Coffee Twins · Bageri. Prices sourced Sept 2025.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class CoffeeCard extends StatelessWidget {
  const CoffeeCard({super.key, required this.coffee});

  final CoffeeProfile coffee;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth > 800;
        
        return Card(
          margin: EdgeInsets.symmetric(
            vertical: 8,
            horizontal: isDesktop ? 0 : 0,
          ),
          elevation: 3,
          child: InkWell(
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => CoffeeDetailScreen(coffee: coffee),
                ),
              );
            },
            child: Padding(
              padding: EdgeInsets.all(isDesktop ? 20 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          coffee.name,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      const Icon(Icons.chevron_right),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    coffee.description,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: coffee.tastingNotes
                        .map(
                          (note) => Chip(
                            label: Text(note),
                            backgroundColor:
                                Theme.of(context).colorScheme.surfaceVariant,
                          ),
                        )
                        .toList(growable: false),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class CoffeeDetailScreen extends StatefulWidget {
  const CoffeeDetailScreen({super.key, required this.coffee});

  final CoffeeProfile coffee;

  @override
  State<CoffeeDetailScreen> createState() => _CoffeeDetailScreenState();
}

class _CoffeeDetailScreenState extends State<CoffeeDetailScreen> {
  late final PairingService _pairingService;
  late Future<List<PairingRecommendation>> _pairingsFuture;

  @override
  void initState() {
    super.initState();
    _pairingService = PairingService(_pastryMenu);
    _pairingsFuture = _pairingService.recommend(widget.coffee);
  }

  @override
  void dispose() {
    _pairingService.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final coffee = widget.coffee;

    return Scaffold(
      appBar: AppBar(
        title: Text(coffee.name),
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isDesktop = constraints.maxWidth > 800;
          final horizontalPadding = isDesktop ? 24.0 : 16.0;
          
          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: isDesktop ? 900 : double.infinity,
              ),
              child: ListView(
                padding: EdgeInsets.all(horizontalPadding),
                children: [
                  Text(
                    coffee.description,
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Origin: ${coffee.origin}',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  Text(
                    'Roaster: ${coffee.roaster}',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  if (coffee.recipe != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      coffee.recipe!,
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(color: Colors.grey.shade300),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Text(
                    'Recommended Pastry Pairings',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 12),
                  FutureBuilder<List<PairingRecommendation>>(
                    future: _pairingsFuture,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Center(child: CircularProgressIndicator()),
                        );
                      }

                      if (snapshot.hasError) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Something went wrong fetching pairings. Showing local suggestions instead.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            const SizedBox(height: 12),
                          ..._buildPairingTiles(
                              context,
                              [],
                            ),
                            const SizedBox(height: 12),
                            TextButton(
                              onPressed: _retryPairings,
                              child: const Text('Retry pairings'),
                            ),
                          ],
                        );
                      }

                      final pairings = snapshot.data ?? <PairingRecommendation>[];
                      if (pairings.isEmpty) {
                        return const Text(
                          'No pairing suggestions available right now. Please try again later.',
                        );
                      }

                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          ..._buildPairingTiles(context, pairings),
                          const SizedBox(height: 24),
                          SizedBox(
                            width: isDesktop ? null : double.infinity,
                            child: FilledButton.icon(
                              onPressed: () => _showCheckoutDialog(pairings),
                              icon: const Icon(Icons.shopping_bag),
                              label: const Text('Add pairing to checkout'),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _retryPairings() {
    setState(() {
      _pairingsFuture = _pairingService.recommend(widget.coffee);
    });
  }

  void _showCheckoutDialog(List<PairingRecommendation> recommendations) {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        final isDesktop = MediaQuery.of(ctx).size.width > 600;
        
        return AlertDialog(
          title: const Text('Pilot Checkout Stub'),
          content: SizedBox(
            width: isDesktop ? 400 : null,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Coffee: ${widget.coffee.name}'),
                const SizedBox(height: 8),
                const Text('Recommended pastries:'),
                ...recommendations.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(left: 8, top: 4),
                    child: Text(
                      '- ${item.pastry.name} (${item.pastry.vendor})',
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'This dialog mimics the hand-off to the delivery basket. '
                  'Hook into your existing cart API here for a production flow.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  List<Widget> _buildPairingTiles(
    BuildContext context,
    List<PairingRecommendation> pairings,
  ) {
    final effectivePairings = pairings.isNotEmpty
        ? pairings
        : _pairingService._ruleBasedRecommend(
            widget.coffee,
            limit: 3,
          );

    return effectivePairings
        .map(
          (recommendation) => _PairingTile(
            recommendation: recommendation,
          ),
        )
        .toList(growable: false);
  }
}

class _PairingTile extends StatelessWidget {
  const _PairingTile({required this.recommendation});

  final PairingRecommendation recommendation;

  @override
  Widget build(BuildContext context) {
    final pastry = recommendation.pastry;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    pastry.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                _MatchScoreBadge(score: recommendation.matchScore),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              '${pastry.vendor} · €${pastry.price.toStringAsFixed(2)}',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 8),
            Text(
              recommendation.reason,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: pastry.descriptors
                  .map(
                    (descriptor) => Chip(
                      label: Text(descriptor),
                    ),
                  )
                  .toList(growable: false),
            ),
          ],
        ),
      ),
    );
  }
}

class _MatchScoreBadge extends StatelessWidget {
  const _MatchScoreBadge({required this.score});

  final int score;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: _scoreColor(score),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Text(
        '$score%',
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          color: Colors.black87,
        ),
      ),
    );
  }

  Color _scoreColor(int score) {
    if (score >= 85) {
      return const Color(0xFFB7F399);
    }
    if (score >= 70) {
      return const Color(0xFFF9F48B);
    }
    return const Color(0xFFF5B6B6);
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

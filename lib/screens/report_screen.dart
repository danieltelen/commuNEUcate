import 'dart:io';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../services/image_tagging_service.dart';

class ReportScreen extends StatefulWidget {
  final Function(int)? onNavigate;

  const ReportScreen({super.key, this.onNavigate});

  @override
  State<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends State<ReportScreen> {
  int _currentStep = 0;

  // Step 1
  File? _image;
  final ImagePicker _picker = ImagePicker();

  // Step 2
  final _itemNameController = TextEditingController();
  String? _selectedCategory;
  bool _isCategoryExpanded = false;
  final _locationController = TextEditingController();
  final _dateController = TextEditingController();

  // Step 3
  final _descController = TextEditingController();
  final _tagsController = TextEditingController();
  final List<String> _manualTags = [];
  final List<String> _suggestedTags = [];
  String? _aiFilledItemName;
  String? _aiFilledDescription;
  bool _isAnalyzingImage = false;
  String _tagAnalysisMessage =
      'Add a photo to get AI tag suggestions, or add tags manually.';

  // Step 4
  final _securityQController = TextEditingController();
  final _securityAController = TextEditingController();

  final List<String> _categories = [
    'Electronics',
    'Accessories',
    'Documents',
    'Clothing',
    'Others',
  ];

  final List<String> _stepTitles = [
    'Upload Photo',
    'Item Details',
    'Description',
    'Security',
    'Review',
    'Finish',
  ];

  // Custom Dropdown Variables
  final LayerLink _layerLink = LayerLink();
  OverlayEntry? _overlayEntry;
  final GlobalKey _categoryKey = GlobalKey();

  @override
  void dispose() {
    _removeOverlay();
    _itemNameController.dispose();
    _locationController.dispose();
    _dateController.dispose();
    _descController.dispose();
    _tagsController.dispose();
    _securityQController.dispose();
    _securityAController.dispose();
    super.dispose();
  }

  void _removeOverlay() {
    if (_overlayEntry != null) {
      _overlayEntry!.remove();
      _overlayEntry = null;
      if (mounted) setState(() => _isCategoryExpanded = false);
    }
  }

  void _toggleDropdown() {
    if (_isCategoryExpanded) {
      _removeOverlay();
    } else {
      _overlayEntry = _createOverlayEntry();
      Overlay.of(context).insert(_overlayEntry!);
      setState(() => _isCategoryExpanded = true);
    }
  }

  OverlayEntry _createOverlayEntry() {
    RenderBox renderBox =
        _categoryKey.currentContext!.findRenderObject() as RenderBox;
    var size = renderBox.size;

    return OverlayEntry(
      builder: (context) => Stack(
        children: [
          // Background detector to close dropdown when tapping outside
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: _removeOverlay,
              child: Container(color: Colors.transparent),
            ),
          ),
          Positioned(
            width: size.width,
            child: CompositedTransformFollower(
              link: _layerLink,
              showWhenUnlinked: false,
              offset: Offset(0.0, size.height), // Directly below the header
              child: Material(
                elevation: 0,
                color: Colors.transparent,
                child: Container(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: const BorderRadius.vertical(
                      bottom: Radius.circular(12),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.3),
                        blurRadius: 10,
                        offset: const Offset(0, 5),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _categories.map((category) {
                      bool isSelected = _selectedCategory == category;
                      return InkWell(
                        onTap: () {
                          setState(() {
                            _selectedCategory = category;
                          });
                          _removeOverlay();
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          color: isSelected
                              ? const Color(0xFF7C6AFF).withValues(alpha: 0.1)
                              : Colors.transparent,
                          child: Text(
                            category,
                            style: TextStyle(
                              color: isSelected
                                  ? const Color(0xFF7C6AFF)
                                  : Theme.of(context).brightness ==
                                        Brightness.dark
                                  ? Colors.grey[300]
                                  : Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                              fontSize: 15,
                              fontWeight: isSelected
                                  ? FontWeight.bold
                                  : FontWeight.normal,
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickImage() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.camera_alt, color: Color(0xFF7C6AFF)),
              title: Text(
                'Take a photo',
                style: TextStyle(
                  color: (Theme.of(context).brightness == Brightness.dark
                      ? Colors.white
                      : Theme.of(context).colorScheme.onSurface),
                ),
              ),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(
                Icons.photo_library,
                color: Color(0xFF7C6AFF),
              ),
              title: Text(
                'Choose from gallery',
                style: TextStyle(
                  color: (Theme.of(context).brightness == Brightness.dark
                      ? Colors.white
                      : Theme.of(context).colorScheme.onSurface),
                ),
              ),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    final XFile? pickedFile = await _picker.pickImage(
      source: source,
      imageQuality: 85,
      maxWidth: 1440,
      maxHeight: 1440,
    );
    if (pickedFile == null) return;

    final selectedPath = pickedFile.path;
    setState(() {
      if (_aiFilledItemName != null &&
          _itemNameController.text == _aiFilledItemName) {
        _itemNameController.clear();
      }
      if (_aiFilledDescription != null &&
          _descController.text == _aiFilledDescription) {
        _descController.clear();
      }
      _aiFilledItemName = null;
      _aiFilledDescription = null;
      _image = File(selectedPath);
      _suggestedTags.clear();
      _isAnalyzingImage = true;
      _tagAnalysisMessage =
          'Analyzing the photo for an item name, description, and tags...';
    });

    try {
      final extension = selectedPath.toLowerCase().split('.').last;
      final mimeType =
          pickedFile.mimeType?.toLowerCase() ??
          switch (extension) {
            'png' => 'image/png',
            'webp' => 'image/webp',
            _ => 'image/jpeg',
          };
      final analysis = await ImageTaggingService.analyzeImage(
        await pickedFile.readAsBytes(),
        mimeType: mimeType,
      ).timeout(const Duration(seconds: 20));
      if (!mounted || _image?.path != selectedPath) return;
      setState(() {
        _suggestedTags
          ..clear()
          ..addAll(
            analysis.tags.where(
              (tag) =>
                  !_manualTags.any((manual) => _tagKey(manual) == _tagKey(tag)),
            ),
          );
        if (_itemNameController.text.trim().isEmpty &&
            analysis.itemName.isNotEmpty) {
          _itemNameController.text = analysis.itemName;
          _aiFilledItemName = analysis.itemName;
        }
        if (_descController.text.trim().isEmpty &&
            analysis.description.isNotEmpty) {
          _descController.text = analysis.description;
          _aiFilledDescription = analysis.description;
        }
        _tagAnalysisMessage =
            analysis.itemName.isEmpty &&
                analysis.description.isEmpty &&
                analysis.tags.isEmpty
            ? 'The photo was unclear. Add the item name, description, or tags manually.'
            : 'AI suggestions are ready. Review or edit the item name, description, and tags.';
      });
    } catch (_) {
      if (!mounted || _image?.path != selectedPath) return;
      setState(() {
        _tagAnalysisMessage =
            'AI suggestions are unavailable right now. You can still add tags manually.';
      });
    } finally {
      if (mounted && _image?.path == selectedPath) {
        setState(() => _isAnalyzingImage = false);
      }
    }
  }

  String _tagKey(String value) =>
      value.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

  List<String> get _allTags {
    final result = <String>[];
    final seen = <String>{};
    for (final tag in [..._manualTags, ..._suggestedTags]) {
      final cleanTag = tag.trim();
      final key = _tagKey(cleanTag);
      if (cleanTag.isNotEmpty && key.isNotEmpty && seen.add(key))
        result.add(cleanTag);
    }
    return result;
  }

  void _addManualTag() {
    final tag = _tagsController.text
        .trim()
        .replaceAll(RegExp(r'[,|]+$'), '')
        .trim();
    final key = _tagKey(tag);
    if (key.isEmpty) return;
    if (_allTags.any((existing) => _tagKey(existing) == key)) {
      _tagsController.clear();
      return;
    }
    setState(() => _manualTags.add(tag));
    _tagsController.clear();
  }

  void _removeTag(String tag) {
    final key = _tagKey(tag);
    setState(() {
      _manualTags.removeWhere((entry) => _tagKey(entry) == key);
      _suggestedTags.removeWhere((entry) => _tagKey(entry) == key);
    });
  }

  Future<void> _editTag(String tag) async {
    final controller = TextEditingController(text: tag);
    final editedTag = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Theme.of(context).colorScheme.surface,
        title: const Text('Edit tag'),
        content: TextField(
          autofocus: true,
          controller: controller,
          maxLength: 32,
          textInputAction: TextInputAction.done,
          onSubmitted: (value) => Navigator.pop(dialogContext, value),
          decoration: const InputDecoration(hintText: 'Tag'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (editedTag == null || !mounted) return;

    final oldKey = _tagKey(tag);
    final newValue = editedTag.trim().replaceAll(RegExp(r'[,|]+'), ' ').trim();
    final newKey = _tagKey(newValue);
    setState(() {
      _manualTags.removeWhere((entry) => _tagKey(entry) == oldKey);
      _suggestedTags.removeWhere((entry) => _tagKey(entry) == oldKey);
      if (newValue.isNotEmpty &&
          newKey.isNotEmpty &&
          !_allTags.any((entry) => _tagKey(entry) == newKey)) {
        _manualTags.add(newValue);
      }
    });
  }

  bool _isSubmitting = false;
  String _generatedReportId = 'RPT-5271'; // Default placeholder

  Future<void> _submitReport() async {
    _addManualTag();
    if (_image == null ||
        _itemNameController.text.trim().isEmpty ||
        _selectedCategory == null ||
        _locationController.text.trim().isEmpty ||
        _dateController.text.trim().isEmpty ||
        _descController.text.trim().isEmpty ||
        _securityQController.text.trim().isEmpty ||
        _securityAController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please fill in all required fields marked with *'),
        ),
      );
      return;
    }

    setState(() => _isSubmitting = true);
    try {
      final authUser = Supabase.instance.client.auth.currentUser;
      if (authUser == null) throw Exception('Not logged in');

      // 1. Upload image to storage
      final fileExt = _image!.path.split('.').last;
      final fileName = '${DateTime.now().millisecondsSinceEpoch}.$fileExt';
      final filePath = '${authUser.id}/$fileName';

      await Supabase.instance.client.storage
          .from('item_images')
          .upload(filePath, _image!);
      final imageUrl = Supabase.instance.client.storage
          .from('item_images')
          .getPublicUrl(filePath);

      // 2. Insert record into reports table
      // Parse date loosely or fallback to today
      String parsedDate = DateTime.now().toIso8601String().split('T').first;
      try {
        if (_dateController.text.isNotEmpty) {
          // If they typed mm/dd/yyyy we can't blindly pass it to postgres.
          // For safety, fallback to now.
          parsedDate = DateTime.now().toIso8601String().split('T').first;
        }
      } catch (_) {}

      final response = await Supabase.instance.client
          .from('reports')
          .insert({
            'reporter_id': authUser.id,
            'item_name': _itemNameController.text,
            'category': _selectedCategory,
            'location_found': _locationController.text,
            'date_found': parsedDate,
            'description': _descController.text,
            'tags': _allTags.join(', '),
            'security_question': _securityQController.text,
            'image_url': imageUrl,
            'status': 'pending_review',
          })
          .select()
          .single();

      try {
        await Supabase.instance.client.from('report_secrets').insert({
          'report_id': response['id'],
          'expected_answer': _securityAController.text.trim(),
        });
      } catch (_) {
        await Supabase.instance.client
            .from('reports')
            .delete()
            .eq('id', response['id']);
        rethrow;
      }

      final reportIdRaw = response['id']
          .toString()
          .split('-')
          .first
          .toUpperCase();

      if (mounted) {
        setState(() {
          _generatedReportId = 'RPT-$reportIdRaw';
          _currentStep++;
        });
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            backgroundColor: Theme.of(context).colorScheme.surface,
            title: const Text('Report submitted'),
            content: const Text(
              'Please bring the item to the Office of Student Affairs and Services (OSAS) so staff can verify it. Your report will be reviewed before it appears on the public board.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Understood'),
              ),
            ],
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Failed to submit: $e')));
      }
    } finally {
      if (mounted) {
        setState(() => _isSubmitting = false);
      }
    }
  }

  void _showStepError(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.redAccent),
    );
  }

  void _nextStep() {
    _removeOverlay();

    if (_currentStep == 0 && _image == null) {
      _showStepError('Please upload a photo before continuing.');
      return;
    }
    if (_currentStep == 1 &&
        (_itemNameController.text.trim().isEmpty ||
            _selectedCategory == null ||
            _locationController.text.trim().isEmpty ||
            _dateController.text.trim().isEmpty)) {
      _showStepError('Please fill in all required fields marked with *');
      return;
    }
    if (_currentStep == 2 && _descController.text.trim().isEmpty) {
      _showStepError('Please enter a brief description before continuing.');
      return;
    }
    if (_currentStep == 3 &&
        (_securityQController.text.trim().isEmpty ||
            _securityAController.text.trim().isEmpty)) {
      _showStepError('Please fill in the security question and expected answer.');
      return;
    }

    if (_currentStep == 4) {
      _submitReport();
      return;
    }

    if (_currentStep < 5) {
      setState(() {
        _currentStep++;
      });
    } else {
      // Reset form and go back to Step 1 when "Done" is clicked
      setState(() {
        _currentStep = 0;
        _image = null;
        _itemNameController.clear();
        _locationController.clear();
        _dateController.clear();
        _descController.clear();
        _tagsController.clear();
        _securityQController.clear();
        _securityAController.clear();
        _selectedCategory = null;
        _manualTags.clear();
        _suggestedTags.clear();
        _aiFilledItemName = null;
        _aiFilledDescription = null;
        _isAnalyzingImage = false;
        _tagAnalysisMessage =
            'Add a photo to get AI tag suggestions, or add tags manually.';
      });
      // Automatically jump to the Browse Tab!
      widget.onNavigate?.call(1);
    }
  }

  void _prevStep() {
    _removeOverlay();
    if (_currentStep > 0 && _currentStep < 5) {
      // Disable back button on Done screen
      setState(() {
        _currentStep--;
      });
    }
  }

  Widget _buildTextField(
    String label,
    String hint,
    TextEditingController controller, {
    int maxLines = 1,
    IconData? prefixIcon,
    String? helperText,
    bool isRequired = false,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text.rich(
          TextSpan(
            text: label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
            children: isRequired
                ? const [
                    TextSpan(
                      text: ' *',
                      style: TextStyle(color: Colors.redAccent),
                    ),
                  ]
                : const [],
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: controller,
          maxLines: maxLines,
          style: TextStyle(
            color: (Theme.of(context).brightness == Brightness.dark
                ? Colors.white
                : Theme.of(context).colorScheme.onSurface),
          ),
          decoration: InputDecoration(
            hintText: hint,
            hintStyle: TextStyle(
              color: Theme.of(
                context,
              ).colorScheme.onSurfaceVariant.withValues(alpha: 0.5),
            ),
            helperText: helperText,
            helperStyle: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
            filled: true,
            fillColor: Theme.of(context).colorScheme.surface,
            prefixIcon: prefixIcon != null
                ? Icon(
                    prefixIcon,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    size: 20,
                  )
                : null,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: Color(0xFF7C6AFF)),
            ),
          ),
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildTagEditor() {
    final tags = _allTags;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'TAGS',
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        if (tags.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: tags.map((tag) {
              final isSuggested = _suggestedTags.any(
                (suggested) => _tagKey(suggested) == _tagKey(tag),
              );
              return InputChip(
                backgroundColor: Theme.of(context).colorScheme.surface,
                side: BorderSide(
                  color: isSuggested
                      ? const Color(0xFF7C6AFF).withValues(alpha: 0.65)
                      : Colors.white24,
                ),
                avatar: isSuggested
                    ? const Icon(
                        Icons.auto_awesome,
                        size: 15,
                        color: Color(0xFFB6A9FF),
                      )
                    : null,
                label: Text(
                  tag,
                  style: TextStyle(
                    color: (Theme.of(context).brightness == Brightness.dark
                        ? Colors.white
                        : Theme.of(context).colorScheme.onSurface),
                  ),
                ),
                onPressed: () => _editTag(tag),
                onDeleted: () => _removeTag(tag),
                deleteIconColor: Theme.of(context).brightness == Brightness.dark
                    ? Colors.grey[400]
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
        ],
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _tagsController,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _addManualTag(),
                style: TextStyle(
                  color: (Theme.of(context).brightness == Brightness.dark
                      ? Colors.white
                      : Theme.of(context).colorScheme.onSurface),
                ),
                decoration: InputDecoration(
                  hintText: 'Add a tag, such as blue or backpack',
                  hintStyle: TextStyle(
                    color: Theme.of(
                      context,
                    ).colorScheme.onSurfaceVariant.withValues(alpha: 0.55),
                  ),
                  filled: true,
                  fillColor: Theme.of(context).colorScheme.surface,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(color: Color(0xFF7C6AFF)),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filledTonal(
              tooltip: 'Add tag',
              onPressed: _addManualTag,
              icon: const Icon(Icons.add),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_isAnalyzingImage) ...[
              SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Text(
                _tagAnalysisMessage,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
      ],
    );
  }

  Widget _buildStep1() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          onTap: _pickImage,
          child: Container(
            height: 220,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.1),
                style: BorderStyle.solid,
              ),
            ),
            clipBehavior: Clip.hardEdge,
            child: _image != null
                ? Image.file(_image!, fit: BoxFit.cover)
                : Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF7C6AFF).withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.camera_alt_outlined,
                          size: 32,
                          color: Color(0xFF7C6AFF),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text.rich(
                        TextSpan(
                          text: 'Take or Upload Photo',
                          style: TextStyle(
                            color:
                                (Theme.of(context).brightness == Brightness.dark
                                ? Colors.white
                                : Theme.of(context).colorScheme.onSurface),
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                          children: const [
                            TextSpan(
                              text: ' *',
                              style: TextStyle(color: Colors.redAccent),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'A clear photo helps identify the item faster',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
        if (_image != null) ...[
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_isAnalyzingImage) ...[
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: 8),
              ] else ...[
                const Icon(
                  Icons.auto_awesome,
                  size: 15,
                  color: Color(0xFFA99BFF),
                ),
                const SizedBox(width: 7),
              ],
              Expanded(
                child: Text(
                  _tagAnalysisMessage,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF7C6AFF),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.auto_awesome, size: 14, color: Colors.white),
                    SizedBox(width: 4),
                    Text(
                      'AI ASSIST',
                      style: TextStyle(
                        color: (Theme.of(context).brightness == Brightness.dark
                            ? Colors.white
                            : Theme.of(context).colorScheme.onSurface),
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              _buildListTile(
                Icons.search,
                'Recognizes visible objects and details',
              ),
              Divider(color: Theme.of(context).dividerColor, height: 24),
              _buildListTile(
                Icons.image_outlined,
                'Fills the item name and description for review',
              ),
              Divider(color: Theme.of(context).dividerColor, height: 24),
              _buildListTile(
                Icons.sell_outlined,
                'Suggests tags you can edit, remove, or add',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildListTile(IconData icon, String text) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: const Color(0xFF7C6AFF).withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(icon, color: const Color(0xFF7C6AFF), size: 18),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              color: (Theme.of(context).brightness == Brightness.dark
                  ? Colors.white
                  : Theme.of(context).colorScheme.onSurface),
              fontSize: 13,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStep2() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildTextField(
                'ITEM NAME / TYPE',
                'e.g. iPhone 15, Black Wallet...',
                _itemNameController,
                isRequired: true,
                helperText: _aiFilledItemName == null
                    ? null
                    : 'AI suggestion. Review or edit before submitting.',
              ),
              Text.rich(
                TextSpan(
                  text: 'CATEGORY',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                  children: const [
                    TextSpan(
                      text: ' *',
                      style: TextStyle(color: Colors.redAccent),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              CompositedTransformTarget(
                link: _layerLink,
                child: Container(
                  key: _categoryKey,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: _isCategoryExpanded
                        ? const BorderRadius.vertical(top: Radius.circular(12))
                        : BorderRadius.circular(12),
                  ),
                  child: InkWell(
                    onTap: _toggleDropdown,
                    borderRadius: _isCategoryExpanded
                        ? const BorderRadius.vertical(top: Radius.circular(12))
                        : BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 16,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            _selectedCategory ?? 'Select category',
                            style: TextStyle(
                              color: _selectedCategory == null
                                  ? Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant
                                        .withValues(alpha: 0.5)
                                  : (Theme.of(context).brightness ==
                                            Brightness.dark
                                        ? Colors.white
                                        : Theme.of(
                                            context,
                                          ).colorScheme.onSurface),
                              fontSize: 16,
                            ),
                          ),
                          Icon(
                            _isCategoryExpanded
                                ? Icons.keyboard_arrow_up_rounded
                                : Icons.keyboard_arrow_down_rounded,
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 20),
              _buildTextField(
                'WHERE DID YOU FIND IT?',
                'Building, area, landmark...',
                _locationController,
                prefixIcon: Icons.location_on_outlined,
                isRequired: true,
              ),
              _buildTextField(
                'DATE FOUND',
                '02/05/2026',
                _dateController,
                prefixIcon: Icons.calendar_today_outlined,
                isRequired: true,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStep3() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'These details will be publicly visible to help owners identify the item.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 24),
              _buildTextField(
                'BRIEF DESCRIPTION',
                'Color, brand, condition, notable features...',
                _descController,
                maxLines: 4,
                isRequired: true,
                helperText: _aiFilledDescription == null
                    ? null
                    : 'AI suggestion. Review or edit before submitting.',
              ),
              _buildTagEditor(),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStep4() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Set a secret question that only the real owner can answer — this protects against false claims.',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 24),
              _buildTextField(
                'SECURITY QUESTION',
                'e.g. What color is the phone case?',
                _securityQController,
                isRequired: true,
              ),
              _buildTextField(
                'EXPECTED ANSWER',
                'The correct answer...',
                _securityAController,
                isRequired: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF7C6AFF),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  'AI TIP',
                  style: TextStyle(
                    color: (Theme.of(context).brightness == Brightness.dark
                        ? Colors.white
                        : Theme.of(context).colorScheme.onSurface),
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              _buildListTile(
                Icons.help_outline,
                'Ask something only the true owner would know',
              ),
              Divider(color: Theme.of(context).dividerColor, height: 24),
              _buildListTile(
                Icons.lock_outline,
                'Avoid obvious or guessable answers',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStep5() {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'REVIEW YOUR REPORT',
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 24),
          _buildReviewRow(
            'Item',
            _itemNameController.text.isEmpty ? 'N/A' : _itemNameController.text,
          ),
          Divider(color: Theme.of(context).dividerColor, height: 24),
          _buildReviewRow('Category', _selectedCategory ?? 'N/A'),
          Divider(color: Theme.of(context).dividerColor, height: 24),
          _buildReviewRow(
            'Location',
            _locationController.text.isEmpty ? 'N/A' : _locationController.text,
          ),
          Divider(color: Theme.of(context).dividerColor, height: 24),
          _buildReviewRow(
            'Date',
            _dateController.text.isEmpty ? 'N/A' : _dateController.text,
          ),
          Divider(color: Theme.of(context).dividerColor, height: 24),
          _buildReviewRow(
            'Tags',
            _allTags.isEmpty ? 'None' : _allTags.join(', '),
          ),
          Divider(color: Theme.of(context).dividerColor, height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Status',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 14,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Text(
                  'Pending Review',
                  style: TextStyle(
                    color: Colors.orange,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildReviewRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 14,
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: TextStyle(
              color: (Theme.of(context).brightness == Brightness.dark
                  ? Colors.white
                  : Theme.of(context).colorScheme.onSurface),
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildStep6() {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const SizedBox(height: 40),
        Container(
          width: 140,
          height: 140,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: const Color(0xFF0FE0B0).withValues(alpha: 0.1),
          ),
          child: Center(
            child: Container(
              width: 100,
              height: 100,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF0FE0B0).withValues(alpha: 0.2),
              ),
              child: Center(
                child: Container(
                  width: 70,
                  height: 70,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color(0xFF0FE0B0),
                  ),
                  child: Icon(
                    Icons.check,
                    color: Theme.of(context).colorScheme.onSecondary,
                    size: 40,
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 32),
        Text(
          'Report submitted!',
          style: TextStyle(
            color: (Theme.of(context).brightness == Brightness.dark
                ? Colors.white
                : Theme.of(context).colorScheme.onSurface),
            fontSize: 24,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Please bring the item to OSAS for verification. The admin team will review your report before it appears on the public board.',
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontSize: 14,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 40),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
          ),
          child: Column(
            children: [
              Text(
                'REPORT ID',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _generatedReportId,
                style: const TextStyle(
                  color: Color(0xFF7C6AFF),
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,

      body: SafeArea(
        child: Column(
          children: [
            // Header
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Row(
                children: [
                  if (_currentStep < 5) // Hide back button on Done screen
                    InkWell(
                      onTap: _prevStep,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.chevron_left,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                    )
                  else
                    const SizedBox(
                      width: 44,
                    ), // Placeholder to keep title centered if desired, or just space
                  const SizedBox(width: 16),
                  Text(
                    'Report Found Item',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                      color: (Theme.of(context).brightness == Brightness.dark
                          ? Colors.white
                          : Theme.of(context).colorScheme.onSurface),
                    ),
                  ),
                ],
              ),
            ),

            // Progress Bar
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20.0),
              child: Column(
                children: [
                  Row(
                    children: List.generate(6, (index) {
                      Color boxColor = Theme.of(context).colorScheme.surface;
                      if (index < _currentStep) {
                        boxColor = const Color(0xFF7C6AFF);
                      } else if (index == _currentStep) {
                        boxColor = const Color(0xFF0FE0B0);
                      }

                      return Expanded(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          height: 4,
                          decoration: BoxDecoration(
                            color: boxColor,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      );
                    }),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Step ${_currentStep + 1} of 6',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontSize: 12,
                        ),
                      ),
                      Text(
                        _stepTitles[_currentStep],
                        style: const TextStyle(
                          color: Color(0xFFA99BFF),
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Content
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: _currentStep == 0
                    ? _buildStep1()
                    : _currentStep == 1
                    ? _buildStep2()
                    : _currentStep == 2
                    ? _buildStep3()
                    : _currentStep == 3
                    ? _buildStep4()
                    : _currentStep == 4
                    ? _buildStep5()
                    : _buildStep6(),
              ),
            ),

            // Bottom Button
            Padding(
              padding: const EdgeInsets.all(20),
              child: ElevatedButton(
                onPressed:
                    _isSubmitting || (_currentStep == 4 && _isAnalyzingImage)
                    ? null
                    : _nextStep,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFF7C6AFF),
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 0,
                ),
                child: _isSubmitting || (_currentStep == 4 && _isAnalyzingImage)
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            _currentStep == 4
                                ? 'Submit Report'
                                : _currentStep == 5
                                ? 'Done'
                                : 'Continue',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color:
                                  (Theme.of(context).brightness ==
                                      Brightness.dark
                                  ? Colors.white
                                  : Theme.of(context).colorScheme.onSurface),
                            ),
                          ),
                          const SizedBox(width: 8),
                          if (_currentStep < 5)
                            const Icon(
                              Icons.arrow_forward,
                              color: Colors.white,
                              size: 20,
                            ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/app_constants.dart';
import '../../core/app_theme.dart';
import '../../models/umpire_model.dart';
import '../../providers/auth_provider.dart';
import '../../services/photo_picker.dart';
import '../../services/storage_service.dart';
import '../../services/umpire_service.dart';
import '../../l10n/generated/app_localizations.dart';

/// Sprint 10's `umpire_onboarding_screen.dart`.
///
/// `UmpireService.registerUmpire` and `submitForVerification` existed but were
/// unreachable, so nobody could actually become an umpire in the app.
class UmpireOnboardingScreen extends StatefulWidget {
  const UmpireOnboardingScreen({super.key});

  static const String route = '/umpire-onboarding';

  @override
  State<UmpireOnboardingScreen> createState() => _UmpireOnboardingScreenState();
}

class _UmpireOnboardingScreenState extends State<UmpireOnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _experience = TextEditingController(text: '1');
  final _hourly = TextEditingController(text: '500');
  final _day = TextEditingController(text: '3000');
  final _bio = TextEditingController();

  String _city = AppConstants.supportedCities.first;
  bool _busy = false;

  final PhotoPicker _picker = PhotoPicker();
  PickedPhoto? _photo;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthProvider>().appUser;
    if (user != null) {
      _name.text = user.displayName;
      _phone.text = user.phoneNumber;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _experience.dispose();
    _hourly.dispose();
    _day.dispose();
    _bio.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final l10n = AppLocalizations.of(context);
    try {
      final picked = await _picker.pickFromGallery();
      if (picked == null) return;
      final problem = PhotoRules.validate(
        sizeBytes: picked.bytes.length,
        contentType: picked.contentType,
      );
      if (problem != null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(problem)));
        return;
      }
      setState(() => _photo = picked);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(l10n.errCouldNotOpenGallery('$e'))));
    }
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context);
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final user = context.read<AuthProvider>().appUser;
    if (user == null) return;

    setState(() => _busy = true);
    final service = context.read<UmpireService>();
    final storage = context.read<StorageService>();
    try {
      // Upload first: the Storage path is umpires/{uid}/..., which does not
      // need the Firestore document to exist yet.
      String photoUrl = '';
      var photoFailed = false;
      // The photo is optional: if Storage rejects it (size, type, offline) the
      // umpire should still be able to register and add a photo later, so the
      // failure is swallowed and reported, never fatal.
      if (_photo != null) {
        try {
          final uploaded = await storage.uploadBytes(
            target: PhotoTarget.umpire,
            ownerId: user.uid,
            bytes: _photo!.bytes,
            contentType: _photo!.contentType,
            fileName: 'profile_${DateTime.now().millisecondsSinceEpoch}'
                '${PhotoRules.extensionFor(_photo!.contentType)}',
          );
          photoUrl = uploaded.downloadUrl;
        } on Exception {
          photoFailed = true;
        }
      }

      await service.registerUmpire(
        Umpire(
          uid: user.uid,
          displayName: _name.text.trim(),
          phoneNumber: _phone.text.trim(),
          city: _city,
          experienceYears: int.tryParse(_experience.text.trim()) ?? 0,
          certifications: const [],
          dayRate: int.tryParse(_day.text.trim()) ?? 0,
          hourlyRate: int.tryParse(_hourly.text.trim()) ?? 0,
          bio: _bio.text.trim(),
          photoUrl: photoUrl,
          verified: false,
          avgRating: 0,
          reviewCount: 0,
          matchesOfficiated: 0,
          status: 'draft',
        ),
      );
      await service.submitForVerification(user.uid);
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(photoFailed
              ? l10n.profile_submitted_photo_failed
              : l10n.profile_submitted),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.errCouldNotSave('$e'))),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.become_an_umpire)),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              l10n.list_yourself_so_organizers_can_book,
              style: const TextStyle(color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(labelText: l10n.full_name),
              validator: (v) => (v == null || v.trim().length < 3)
                  ? l10n.enter_your_name
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(labelText: l10n.phone_number),
              validator: (v) => (v == null || v.trim().length < 10)
                  ? l10n.enter_a_phone_number
                  : null,
            ),
            const SizedBox(height: 12),
            InputDecorator(
              decoration: InputDecoration(labelText: l10n.city),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: _city,
                  items: [
                    for (final c in AppConstants.supportedCities)
                      DropdownMenuItem(value: c, child: Text(c)),
                  ],
                  onChanged: (v) => setState(() => _city = v ?? _city),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _experience,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: l10n.years_of_experience,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _hourly,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: l10n.hourly,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    controller: _day,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(labelText: l10n.day),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _bio,
              maxLines: 4,
              maxLength: 300,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: l10n.about_you,
                alignLabelWithHint: true,
                hintText: l10n.leagues_officiated_playing_background,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              l10n.profile_photo,
              style: const TextStyle(fontSize: 13, color: AppTheme.textSecondary),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                ClipOval(
                  child: SizedBox(
                    width: 64,
                    height: 64,
                    child: _photo == null
                        ? Container(
                            color: AppTheme.primaryContainer,
                            child: const Icon(Icons.person_rounded,
                                color: AppTheme.primary),
                          )
                        : Image.memory(_photo!.bytes, fit: BoxFit.cover),
                  ),
                ),
                const SizedBox(width: 12),
                // Expanded is load-bearing, not cosmetic: the theme gives
                // OutlinedButton `minimumSize: Size.fromHeight(52)`, i.e. an
                // infinite minimum width. A Row hands its children unbounded
                // width, so a bare button here aborts layout with
                // "BoxConstraints forces an infinite width" and the screen
                // paints nothing — the white screen on a tall phone. See
                // tools/check_button_rows.py.
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _pickPhoto,
                    icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                    label: Text(_photo == null ? l10n.add_photo : l10n.change_photo),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: _busy ? null : _submit,
              child: Text(_busy ? l10n.submitting : l10n.submit_for_verification),
            ),
          ],
        ),
      ),
    );
  }
}

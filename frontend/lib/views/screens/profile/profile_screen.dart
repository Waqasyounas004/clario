import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../../../core/constants/app_strings.dart';
import '../../../core/constants/news_countries.dart';
import '../../../core/routes/app_routes.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/input_sanitizer.dart';
import '../../../core/utils/validators.dart';
import '../../../core/errors/app_error.dart';
import '../../../data/models/news_explanation.dart';
import '../../../viewmodels/auth_viewmodel.dart';
import '../../../viewmodels/bookmarks_viewmodel.dart';
import '../../../viewmodels/news_viewmodel.dart';
import '../../../viewmodels/profile_viewmodel.dart';
import '../../widgets/error_view.dart';
import '../../widgets/news_image.dart';
import '../../widgets/responsive_center.dart';

void _snack(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// Profile tab: photo, name, email, saved articles, preferences, about, logout, delete account.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  Future<void> _logout(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(AppStrings.logout),
        content: const Text(AppStrings.logoutConfirm),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text(AppStrings.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text(AppStrings.logout)),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await context.read<AuthViewModel>().logout();
    if (!context.mounted) return;
    Navigator.pushNamedAndRemoveUntil(context, AppRoutes.login, (_) => false);
  }

  Future<void> _deleteAccount(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(Icons.warning_amber_rounded, color: Theme.of(ctx).colorScheme.error),
        title: const Text(AppStrings.deleteAccountTitle),
        content: const Text(AppStrings.deleteAccountWarning),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text(AppStrings.cancel)),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text(AppStrings.deleteAccountConfirm),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;

    // Blocking progress dialog while the account is deleted
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
              SizedBox(width: 16),
              Expanded(child: Text(AppStrings.deletingAccount)),
            ],
          ),
        ),
      ),
    );
    final vm = context.read<AuthViewModel>();
    final deleted = await vm.deleteAccount();
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop(); // close the progress dialog

    if (deleted) {
      Navigator.pushNamedAndRemoveUntil(context, AppRoutes.login, (_) => false);
    } else {
      final error = vm.error;
      // An expired session already opened the Login screen.
      if (error == null || error.sessionExpired) return;
      showErrorSnackBar(context, error, onRetry: () {
        if (context.mounted) _deleteAccount(context);
      });
    }
  }

  Future<void> _editName(BuildContext context, String current) async {
    final controller = TextEditingController(text: current);
    final formKey = GlobalKey<FormState>();
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Edit name'),
        content: Form(
          key: formKey,
          child: TextFormField(
            controller: controller,
            autofocus: true,
            maxLength: 50,
            decoration: const InputDecoration(labelText: 'Name'),
            validator: Validators.name,
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text(AppStrings.cancel)),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.pop(ctx, InputSanitizer.clean(controller.text));
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (newName == null || newName == current || !context.mounted) return;
    final error = await context.read<ProfileViewModel>().saveName(newName);
    if (!context.mounted) return;
    if (error != null) {
      if (!error.sessionExpired) showErrorSnackBar(context, error);
      return;
    }
    context.read<AuthViewModel>().updateName(newName);
    _snack(context, 'Name updated');
  }

  void _about(BuildContext context) {
    showAboutDialog(
      context: context,
      applicationName: AppStrings.appName,
      applicationVersion: '1.0',
      applicationIcon: const Icon(Icons.newspaper, size: 40),
      children: const [Text(AppStrings.aboutText)],
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthViewModel>().user;
    final profile = context.watch<ProfileViewModel>();
    final theme = Theme.of(context);
    final name = profile.name.isNotEmpty ? profile.name : AppStrings.guest;

    return Scaffold(
      appBar: AppBar(title: const Text(AppStrings.navProfile)),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 24),
        children: [
          ResponsiveCenter(
            maxWidth: 600,
            child: Column(
              children: [
                _AvatarPicker(name: name),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(name,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                    ),
                    IconButton(
                      tooltip: 'Edit name',
                      icon: const Icon(Icons.edit_outlined, size: 20),
                      onPressed: user == null ? null : () => _editName(context, profile.name),
                    ),
                  ],
                ),
                if (user != null && user.email.isNotEmpty) ...[
                  Text(user.email, style: theme.textTheme.bodyMedium),
                ],
                const SizedBox(height: 24),
                const _SavedArticles(),
                const SizedBox(height: 16),
                const _Preferences(),
                const SizedBox(height: 24),
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: const Text(AppStrings.about),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _about(context),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _logout(context),
                    icon: Icon(Icons.logout, color: theme.colorScheme.error),
                    label: Text(AppStrings.logout, style: TextStyle(color: theme.colorScheme.error)),
                    style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  ),
                ),
                const SizedBox(height: 24),
                TextButton.icon(
                  onPressed: () => _deleteAccount(context),
                  icon: Icon(Icons.delete_forever_outlined, color: theme.colorScheme.error),
                  label: Text(AppStrings.deleteAccount, style: TextStyle(color: theme.colorScheme.error)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Photo (uploaded, Google / Facebook, or the first letter of the name) with a camera button.
class _AvatarPicker extends StatelessWidget {
  const _AvatarPicker({required this.name});

  final String name;

  Future<void> _pick(BuildContext context) async {
    final vm = context.read<ProfileViewModel>();
    final XFile? file;
    try {
      file =
          await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1024, maxHeight: 1024, imageQuality: 85);
    } catch (_) {
      if (context.mounted) _snack(context, 'Could not open the photo picker.');
      return;
    }
    if (file == null) return; // cancelled
    final error = await vm.uploadPhoto(await file.readAsBytes());
    if (context.mounted) _snack(context, error ?? 'Profile photo updated');
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ProfileViewModel>();
    final theme = Theme.of(context);
    final url = vm.photoUrl;
    final initial = name.isNotEmpty ? name[0].toUpperCase() : '?';
    return Stack(
      children: [
        CircleAvatar(
          radius: 46,
          backgroundColor: theme.colorScheme.primary,
          foregroundImage: url != null ? NetworkImage(url) : null,
          onForegroundImageError: url != null ? (_, __) {} : null,
          child: Text(initial,
              style: theme.textTheme.headlineMedium
                  ?.copyWith(color: theme.colorScheme.onPrimary, fontWeight: FontWeight.w700)),
        ),
        if (vm.uploading) const Positioned.fill(child: Center(child: CircularProgressIndicator())),
        Positioned(
          right: -4,
          bottom: -4,
          child: IconButton.filledTonal(
            tooltip: 'Change photo',
            iconSize: 18,
            icon: const Icon(Icons.photo_camera_outlined),
            onPressed: vm.uploading ? null : () => _pick(context),
          ),
        ),
      ],
    );
  }
}

/// "Saved articles": title, source, time saved, image; tap opens the article, remove button.
class _SavedArticles extends StatelessWidget {
  const _SavedArticles();

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<BookmarksViewModel>();
    final theme = Theme.of(context);
    final Widget body;
    if (vm.loading && !vm.loaded) {
      body = const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()));
    } else if (vm.error != null && !vm.loaded) {
      body = ListTile(
        leading: const Icon(Icons.error_outline),
        title: Text(vm.error!.message),
        trailing: TextButton(onPressed: vm.load, child: const Text('Retry')),
      );
    } else if (vm.items.isEmpty) {
      body = const ListTile(
        leading: Icon(Icons.bookmark_border),
        title: Text('No saved articles yet'),
        subtitle: Text('Tap the bookmark icon on any article to save it here.'),
      );
    } else {
      body = Column(
        children: [
          for (final b in vm.items)
            ListTile(
              leading: SizedBox(
                width: 64,
                height: 48,
                child: NewsImage(url: b.hasImage ? b.image : null, height: 48, borderRadius: BorderRadius.circular(6)),
              ),
              title: Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text('${b.source ?? 'Unknown source'} · saved ${Formatters.timeAgo(b.savedAt)}',
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => Navigator.pushNamed(context, AppRoutes.newsDetail, arguments: b.toNewsArticle()),
              trailing: IconButton(
                tooltip: 'Remove',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  try {
                    await vm.remove(b.url);
                    if (context.mounted) _snack(context, 'Removed');
                  } on AppError catch (e) {
                    if (context.mounted) showErrorSnackBar(context, e);
                  }
                },
              ),
            ),
        ],
      );
    }
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text('Saved articles', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          ),
          body,
        ],
      ),
    );
  }
}

/// Default explanation level (profiles.preferred_level) and news country (profiles.country + local).
class _Preferences extends StatelessWidget {
  const _Preferences();

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ProfileViewModel>();
    final country = context.watch<NewsViewModel>().country;
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Preferences', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            DropdownButtonFormField<ExplainLevel>(
              initialValue: vm.level,
              key: ValueKey('level-${vm.level.apiValue}'),
              isExpanded: true, // narrow phones: shorten the text instead of overflowing
              decoration: const InputDecoration(
                labelText: 'Default explanation level',
                prefixIcon: Icon(Icons.auto_awesome_outlined),
              ),
              items: [
                for (final l in ExplainLevel.values)
                  DropdownMenuItem(
                    value: l,
                    child: Text('${l.label} – ${l.hint}', maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (l) async {
                if (l == null) return;
                final error = await vm.setLevel(l);
                if (!context.mounted) return;
                if (error != null) {
                  if (!error.sessionExpired) showErrorSnackBar(context, error);
                } else {
                  _snack(context, 'Default level saved');
                }
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              initialValue: country.code,
              key: ValueKey('country-${country.code}'),
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Default news country', prefixIcon: Icon(Icons.public)),
              items: [
                for (final c in NewsCountries.all) DropdownMenuItem(
                    value: c.code,
                    child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (code) {
                vm.setCountry(NewsCountries.byCode(code));
                _snack(context, 'Default country saved');
              },
            ),
          ],
        ),
      ),
    );
  }
}

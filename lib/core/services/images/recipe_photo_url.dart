// Apply the same rule to new library results and previously saved recipes.
// A thumbnail is a single file. Never pass through URL parameters, user
// information, path traversal or a host supplied by another source.
final _mealPhoto = RegExp(
  r'^https://(?:www\.)?themealdb\.com/images/media/meals/'
  r'[a-zA-Z0-9_-]{1,128}\.(?:jpe?g|png|webp)$',
);

String? recipePhotoUrl(Object? value) =>
    value is String && _mealPhoto.hasMatch(value) ? value : null;

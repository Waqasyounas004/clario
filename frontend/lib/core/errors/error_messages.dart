// =====================================================================================
// ERROR MESSAGE STYLE GUIDE (Clario)
//
// 1. Say what happened + what to do next. At most 2 short sentences.
// 2. Plain words, sentence case, end with a full stop.
// 3. No "Oops", no exclamation marks, no blaming the user ("you entered wrong ...").
// 4. No technical terms: no status codes, no "server error", "exception", "null",
//    "JSON", "token", "Supabase", "API", provider names or field keys.
// 5. Never reveal private facts: login errors never say whether the email or the
//    password was wrong; password reset never says whether an account exists.
// 6. Every user-visible error text lives in THIS file (easy to translate later).
//    Field validation texts (Step 4) live in core/utils/validators.dart.
// =====================================================================================

/// All user-visible error texts.
class ErrorMessages {
  ErrorMessages._();

  // ---- general
  static const String unknown = 'Something went wrong. Please try again.';
  static const String offline = "You're offline. Check your internet connection and try again.";
  static const String timeout = 'This is taking longer than usual. Please try again.';
  static const String serverError = 'Something went wrong on our side. Please try again in a moment.';
  static const String serviceUnavailable = "This service isn't available right now. Please try again in a few minutes.";
  static const String badRequest = "This request couldn't be completed. Please check it and try again.";
  static const String invalidInput = 'Some details are not valid. Please check them and try again.';
  static const String tooLarge = 'This is too long to send. Please shorten it and try again.';
  static const String notFound = "We couldn't find what you were looking for.";
  static const String noPermission = "You don't have permission to do that.";
  static const String duplicate = 'This already exists.';
  static const String tooManyRequests = 'Too many requests right now. Please wait a moment and try again.';
  static const String commentLimit = "You've reached today's limit of 30 comments. Please try again tomorrow.";
  static const String dailyLimit = "You've reached today's limit. Please try again tomorrow.";

  // ---- session / auth
  static const String sessionExpired = 'Your session has expired. Please log in again.';
  static const String invalidCredentials = 'Email or password is incorrect.';
  static const String emailExists = 'An account with this email already exists.';
  static const String weakPassword =
      'Please choose a stronger password: at least 8 characters with a letter and a number.';
  static const String leakedPassword = 'This password has appeared in a data leak. Please choose a different one.';
  static const String samePassword = 'Your new password must be different from your old one.';
  static const String tooManyAttempts = 'Too many attempts. Please wait a few minutes and try again.';
  static const String emailNotConfirmed = 'Please confirm your email first. Check your inbox for the link.';
  static const String signupDisabled = "New sign-ups are turned off right now. Please try again later.";
  static const String invalidEmail = 'Please enter a valid email address.';
  static const String linkExpired = 'This link has expired. Please ask for a new one.';
  static const String linkInvalid =
      "This link didn't work. Open it on the same device and browser, or ask for a new one.";
  static const String googleFailed = "Google sign-in didn't work. Please try again.";
  static const String facebookFailed = "Facebook sign-in didn't work. Please try again.";
  static const String facebookNoEmail =
      "We couldn't get an email address from Facebook. Please sign up with email or Google instead.";
  static const String facebookAppInTesting =
      'Facebook login is still in testing and only works for invited testers. Please use email or Google for now.';
  static const String loginFailed = "We couldn't log you in. Please try again.";
  static const String signupFailed = "We couldn't create your account. Please try again.";
  static const String deleteFailed = "We couldn't delete your account. Please try again.";
  static const String newsUnavailable = "News isn't available right now. Please try again in a few minutes.";

  // ---- password reset (always the same text: never reveals if the account exists)
  static const String resetLinkSent = "If an account exists for this email, we've sent a reset link.";
  static const String passwordUpdated = 'Your password has been updated.';

  // ---- action buttons
  static const String actionLogInInstead = 'Log in instead';
  static const String actionTryAgain = 'Try again';
  static const String actionLogInAgain = 'Log in';
  static const String actionRetry = 'Retry';

  // ---- other screens
  static const String pageNotFound = "This page doesn't exist. Go back and try again.";
}

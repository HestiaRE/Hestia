<?php

use function Hestiacp\quoteshellarg\quoteshellarg;

$TAB = "SERVER";

// Main include
include $_SERVER["DOCUMENT_ROOT"] . "/inc/main.php";

// Check user
if ($_SESSION["userContext"] != "admin") {
	header("Location: /list/user");
	exit();
}

if (!empty($_POST)) {
	// Same gap as the panel service config page: the global wall needs an Origin header to act.
	verify_csrf($_POST);
	if (!empty($_POST["v_app_name"]) && $_SESSION["APP_NAME"] != $_POST["v_app_name"]) {
		exec(
			HESTIA_CMD .
				"h-change-sys-config-value APP_NAME " .
				quoteshellarg($_POST["v_app_name"]),
			$output,
			$return_var,
		);
		check_return_code($return_var, $output);
	}
	if (!empty($_POST["v_title"]) && $_SESSION["TITLE"] != $_POST["v_title"]) {
		$output = [];
		exec(
			HESTIA_CMD . "h-change-sys-config-value TITLE " . quoteshellarg($_POST["v_title"]),
			$output,
			$return_var,
		);
		check_return_code($return_var, $output);
	}
	if (
		!empty($_POST["v_subject_email"]) &&
		$_SESSION["SUBJECT_EMAIL"] != $_POST["v_subject_email"]
	) {
		$output = [];
		exec(
			HESTIA_CMD .
				"h-change-sys-config-value SUBJECT_EMAIL " .
				quoteshellarg($_POST["v_subject_email"]),
			$output,
			$return_var,
		);
		check_return_code($return_var, $output);
	}
	if (!empty($_POST["v_hide_docs"]) && $_SESSION["HIDE_DOCS"] != $_POST["v_hide_docs"]) {
		$output = [];
		exec(
			HESTIA_CMD .
				"h-change-sys-config-value HIDE_DOCS " .
				quoteshellarg($_POST["v_hide_docs"]),
			$output,
			$return_var,
		);
		check_return_code($return_var, $output);
	}

	if (!empty($_POST["v_from_name"]) && $_SESSION["FROM_NAME"] != $_POST["v_from_name"]) {
		$output = [];
		exec(
			HESTIA_CMD .
				"h-change-sys-config-value FROM_NAME " .
				quoteshellarg($_POST["v_from_name"]),
			$output,
			$return_var,
		);
		check_return_code($return_var, $output);
	}
	if (!empty($_POST["v_from_email"]) && $_SESSION["FROM_EMAIL"] != $_POST["v_from_email"]) {
		$output = [];
		exec(
			HESTIA_CMD .
				"h-change-sys-config-value FROM_EMAIL " .
				quoteshellarg($_POST["v_from_email"]),
			$output,
			$return_var,
		);
		check_return_code($return_var, $output);
	}
	if (!empty($_POST["v_hide_docs"]) && $_SESSION["HIDE_DOCS"] != $_POST["v_hide_docs"]) {
		$output = [];
		exec(
			HESTIA_CMD .
				"h-change-sys-config-value HIDE_DOCS " .
				quoteshellarg($_POST["v_hide_docs"]),
			$output,
			$return_var,
		);
		check_return_code($return_var, $output);
	}
	if (empty($_SESSION["error_msg"]) && !empty($_POST["v_theme"]) && $_POST["v_theme"] != $_SESSION["THEME"]) {
		$output = [];
		exec(HESTIA_CMD . "h-change-sys-config-value THEME " . quoteshellarg($_POST["v_theme"]), $output, $return_var);
		check_return_code($return_var, $output);
	}
	// An unticked checkbox sends nothing, so absent means users may pick their own theme.
	$v_policy_user_change_theme = empty($_POST["v_policy_user_change_theme"]) ? "yes" : "no";
	if (empty($_SESSION["error_msg"]) && $v_policy_user_change_theme != $_SESSION["POLICY_USER_CHANGE_THEME"]) {
		$output = [];
		exec(
			HESTIA_CMD . "h-change-sys-config-value POLICY_USER_CHANGE_THEME " . quoteshellarg($v_policy_user_change_theme),
			$output,
			$return_var,
		);
		check_return_code($return_var, $output);
		unset($_SESSION["userTheme"]);
	}
	if (
		empty($_SESSION["error_msg"]) &&
		!empty($_POST["v_theme_accent"]) &&
		$_POST["v_theme_accent"] != ($_SESSION["THEME_ACCENT"] ?? "")
	) {
		$output = [];
		exec(
			HESTIA_CMD . "h-change-sys-config-value THEME_ACCENT " . quoteshellarg($_POST["v_theme_accent"]),
			$output,
			$return_var,
		);
		check_return_code($return_var, $output);
	}
	foreach (["login", "header"] as $slot) {
		if (!empty($_SESSION["error_msg"])) {
			break;
		}
		$field = "v_logo_" . $slot;
		$upload = $_FILES[$field] ?? null;
		$output = [];
		if (!empty($_POST[$field . "_reset"])) {
			exec(HESTIA_CMD . "h-change-sys-logo " . quoteshellarg($slot), $output, $return_var);
			check_return_code($return_var, $output);
		} elseif ($upload && $upload["error"] === UPLOAD_ERR_OK && is_uploaded_file($upload["tmp_name"])) {
			exec(
				HESTIA_CMD . "h-change-sys-logo " . quoteshellarg($slot) . " " . quoteshellarg($upload["tmp_name"]),
				$output,
				$return_var,
			);
			check_return_code($return_var, $output);
		} elseif ($upload && $upload["error"] !== UPLOAD_ERR_NO_FILE) {
			$_SESSION["error_msg"] = sprintf(_("The upload failed (code %s)."), $upload["error"]);
		}
	}
	if (empty($_SESSION["error_msg"])) {
		$_SESSION["ok_msg"] = _("Changes have been saved.");
	}
}

// Check system configuration
$data = cli_json("h-list-sys-config json");

$sys_arr = $data["config"];
foreach ($sys_arr as $key => $value) {
	$_SESSION[$key] = $value;
}

$v_title = $_SESSION["TITLE"];
$v_app_name = $_SESSION["APP_NAME"];
$v_hide_docs = $_SESSION["HIDE_DOCS"];
$v_from_name = $_SESSION["FROM_NAME"];
$v_from_email = $_SESSION["FROM_EMAIL"];
$v_subject_email = $_SESSION["SUBJECT_EMAIL"];

$themes = cli_json("h-list-sys-themes json");
$v_theme = $_SESSION["THEME"];
$v_theme_accent = $_SESSION["THEME_ACCENT"] ?? "green";
// The registry holds the accepted set; the labels only translate it. Unreadable, the labels stand in.
$accent_labels = [
	"green" => _("Green"),
	"orange" => _("Orange"),
	"violet" => _("Violet"),
	"blue" => _("Blue"),
	"yellow" => _("Yellow"),
	"beige" => _("Beige"),
	"darkred" => _("Dark Red"),
];
$registry = json_decode((string) @file_get_contents($_SERVER["HESTIA"] . "/share/hestia/sys-keys.json"), true);
$accents = [];
foreach ($registry["keys"]["THEME_ACCENT"]["values"] ?? array_keys($accent_labels) as $value) {
	$accents[$value] = $accent_labels[$value] ?? ucfirst($value);
}
$logo_slots = [
	"login" => ["label" => _("Login Logo"), "file" => "logo", "size" => "108 × 120 px", "width" => 108, "height" => 120],
	"header" => ["label" => _("Header Logo"), "file" => "logo-header", "size" => "72 × 29 px", "width" => 72, "height" => 29],
];
foreach ($logo_slots as $slot => $logo) {
	$logo_slots[$slot]["custom"] = str_starts_with(brand_logo($logo["file"]), "/images/custom/");
}
// Render page
render_page($user, $TAB, "edit_branding");

// Flush session messages
unset($_SESSION["error_msg"]);
unset($_SESSION["ok_msg"]);

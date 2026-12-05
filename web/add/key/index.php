<?php

use function Hestiacp\quoteshellarg\quoteshellarg;

ob_start();
$TAB = "USER";

// Main include
include $_SERVER["DOCUMENT_ROOT"] . "/inc/main.php";
deny_root_target();
// ?alias=1: the customer or the admin at the secondary user's keys. A secondary user only ever has its own.
$key_alias = !$is_alias && !empty($_GET["alias"]) ? "1" : null;
$key_target = $is_alias || $key_alias ? " alias" : "";
// $user takes the admin's ?user= only inside the POST branch below; the page names the target on GET too.
$key_owner = $_SESSION["userContext"] === "admin" && !empty($_GET["user"]) ? quoteshellarg($_GET["user"]) : $user;
$key_alias_name = $is_alias ? $_SESSION["alias"] : ($key_alias ? cli_json("h-list-user-alias " . $key_owner . " json")["NAME"] ?? "" : "");

// Check POST request
if (!empty($_POST["ok"])) {
	// Check token
	verify_csrf($_POST);

	// Check empty fields
	if (empty($_POST["v_key"])) {
		$errors[] = _("SSH Key");
	}
	if (!empty($errors[0])) {
		foreach ($errors as $i => $error) {
			if ($i == 0) {
				$error_msg = $error;
			} else {
				$error_msg = $error_msg . ", " . $error;
			}
		}
		$_SESSION["error_msg"] = sprintf(_('Field "%s" can not be blank.'), $error_msg);
	}

	if ($_SESSION["userContext"] === "admin" && !empty($_GET["user"])) {
		$user = quoteshellarg($_GET["user"]);
	}

	if (empty($_SESSION["error_msg"])) {
		if ($_POST) {
			//key if key already exists
			$data = cli_json("h-list-user-ssh-key " . $user . " json" . $key_target);
			$idlist = [];
			foreach ($data as $key => $value) {
				$idlist[] = trim($data[$key]["ID"]);
			}

			$v_key_parts = explode(" ", $_POST["v_key"]);
			if (trim($v_key_parts[2] ?? "") === "") {
				$v_key_parts[2] = md5(time());
				$_POST["v_key"] .= " " . $v_key_parts[2];
			}

			// The same key twice is refused by h-add-user-ssh-key, by fingerprint; this keeps the shown ids apart.
			if (in_array($v_key_parts[2], $idlist)) {
				$_SESSION["error_msg"] = _("SSH Key already exists.");
			}
			$v_key = quoteshellarg(trim($_POST["v_key"]));
		}
	}

	if (empty($_SESSION["error_msg"])) {
		exec(HESTIA_CMD . "h-add-user-ssh-key " . $user . " " . $v_key . $key_target, $output, $return_var);
		check_return_code($return_var, $output);
	}
	unset($output);
	// Flush field values on success
	if (empty($_SESSION["error_msg"])) {
		$_SESSION["ok_msg"] = _("SSH Key has been created successfully.");
	}
}
if (empty($v_key)) {
	$v_key = "";
}
render_page($user, $TAB, "add_key");

// Flush session messages
unset($_SESSION["error_msg"]);
unset($_SESSION["ok_msg"]);

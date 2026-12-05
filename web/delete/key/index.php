<?php

use function Hestiacp\quoteshellarg\quoteshellarg;

ob_start();
include $_SERVER["DOCUMENT_ROOT"] . "/inc/main.php";
deny_root_target();
// ?alias=1: the customer or the admin at the secondary user's keys. A secondary user only ever has its own.
$key_alias = !$is_alias && !empty($_GET["alias"]) ? "1" : null;
$key_target = $is_alias || $key_alias ? " alias" : "";

// Check token
verify_csrf($_GET);

if ($_SESSION["userContext"] === "admin" && !empty($_GET["user"])) {
	$user = quoteshellarg($_GET["user"]);
}

if (!empty($_GET["key"])) {
	$v_key = quoteshellarg(trim($_GET["key"]));
	exec(HESTIA_CMD . "h-delete-user-ssh-key " . $user . " " . $v_key . $key_target, $output, $return_var);
	check_return_code($return_var, $output);
}

unset($output);

//die();
$back = $_SESSION["back"];
if (!empty($back)) {
	header("Location: " . $back);
	exit();
}
header("Location: /list/key/" . ($key_alias ? "?alias=1" : ""));
exit();

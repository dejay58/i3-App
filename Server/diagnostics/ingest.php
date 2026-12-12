<?php
declare(strict_types=1);
// Write-only beta diagnostics endpoint. No file listing or read API.
header('Content-Type: application/json');
header('Cache-Control: no-store');
header('X-Content-Type-Options: nosniff');
function stopWith(int $status, string $code): void {
    http_response_code($status); echo json_encode(['status' => $code]); exit;
}
if ($_SERVER['REQUEST_METHOD'] !== 'POST') stopWith(405, 'post_required');
$config = require __DIR__ . '/private/config.php';
$token = $_SERVER['HTTP_X_DIAGNOSTIC_KEY'] ?? '';
if (!is_string($token) || !hash_equals($config['token_sha256'], hash('sha256', $token))) stopWith(401, 'unauthorized');
if ((int)($_SERVER['CONTENT_LENGTH'] ?? 0) > 131072) stopWith(413, 'too_large');
$raw = file_get_contents('php://input', false, null, 0, 131073);
if ($raw === false || strlen($raw) > 131072) stopWith(413, 'too_large');
$body = json_decode($raw, true);
if (!is_array($body) || ($body['schema'] ?? null) !== 1) stopWith(400, 'bad_schema');
$id = $body['packetID'] ?? '';
$install = $body['installationID'] ?? '';
$uuid = '/^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$/D';
if (!is_string($id) || !preg_match($uuid, $id) || !is_string($install) || !preg_match($uuid, $install)) stopWith(400, 'bad_id');
$topKeys = ['schema','packetID','installationID','appVersion','build','createdAt','remainingQuota','backgroundRefreshStatus','lowPowerMode','snapshot','events','crashDebug'];
if (array_diff(array_keys($body), $topKeys)) stopWith(400, 'unexpected_fields');
if (!is_array($body['events'] ?? null) || count($body['events']) > 200) stopWith(400, 'bad_events');
// Reject free-form runtime text. Only typed event codes and numeric protocol status are accepted.
$eventKeys = ['id','date','area','code','httpStatus','oauthCode','bmwCode'];
$areas = ['App','Automatik','Aktualisierung','Abrufbilanz','API','Fehler','SoC','Fahrtenbuch','Mitteilung','12 Volt','Ladekosten','Hintergrund','Sonstiges'];
$codes = ['started','succeeded','failed','skipped','retry','response','sample','trip_detected','classification','opened','background','active','inactive','scheduled','expired','event'];
$oauthCodes = ['invalid_request','invalid_grant','invalid_client','unauthorized_client','invalid_scope','access_denied','temporarily_unavailable','server_error','authorization_pending','slow_down','expired_token'];
foreach ($body['events'] as $event) {
    if (!is_array($event) || array_diff(array_keys($event), $eventKeys)) stopWith(400, 'bad_event_fields');
    if (!is_string($event['id'] ?? null) || !preg_match($uuid, $event['id']) || !in_array($event['area'] ?? '', $areas, true) || !in_array($event['code'] ?? '', $codes, true)) stopWith(400, 'bad_event');
    if (isset($event['oauthCode']) && !in_array($event['oauthCode'], $oauthCodes, true)) stopWith(400, 'bad_oauth_code');
    if (isset($event['bmwCode']) && (!is_string($event['bmwCode']) || !preg_match('/^CU-[0-9]{3}$/D', $event['bmwCode']))) stopWith(400, 'bad_bmw_code');
    if (isset($event['httpStatus']) && (!is_int($event['httpStatus']) || $event['httpStatus'] < 100 || $event['httpStatus'] > 599)) stopWith(400, 'bad_http');
    if (!is_string($event['date'] ?? null) || strtotime($event['date']) === false || strlen($event['date']) > 40) stopWith(400, 'bad_date');
}
$snap = $body['snapshot'] ?? null;
if ($snap !== null) {
    $snapshotKeys = ['fetchedAt','socSource','socTimestamp','chargingState','powerKW','powerTimestamp','estimatedKW','estimateFrom','estimateTo','tripCount','unclassifiedCount','lastAttempt','receivedPower','powerAvailability','measuredSoCSource','measuredSoCTimestamp','chargingEnd'];
    if (!is_array($snap) || array_diff(array_keys($snap), $snapshotKeys)) stopWith(400, 'bad_snapshot');
    $sources = ['vehicle.powertrain.electric.battery.stateOfCharge.displayed','vehicle.drivetrain.batteryManagement.header','vehicle.drivetrain.electricEngine.charging.level'];
    if (isset($snap['socSource']) && !in_array($snap['socSource'], $sources, true)) stopWith(400, 'bad_source');
    if (isset($snap['measuredSoCSource']) && !in_array($snap['measuredSoCSource'], array_slice($sources, 0, 2), true)) stopWith(400, 'bad_measured_source');
    if (isset($snap['powerAvailability']) && !in_array($snap['powerAvailability'], ['not_charging','measured_power','estimate_stored','no_measured_soc','unsynchronized_soc','awaiting_soc_increase'], true)) stopWith(400, 'bad_power_reason');
    if (!in_array($snap['chargingState'] ?? '', ['CHARGING','PLUGGED_IDLE','COMPLETE','UNPLUGGED','ERROR','UNKNOWN'], true)) stopWith(400, 'bad_charging_state');
    foreach (['powerKW','estimatedKW'] as $key) if (isset($snap[$key]) && (!is_numeric($snap[$key]) || $snap[$key] < 0 || $snap[$key] > 100)) stopWith(400, 'bad_power');
    foreach (['tripCount','unclassifiedCount'] as $key) if (!is_int($snap[$key] ?? null) || $snap[$key] < 0 || $snap[$key] > 1000000) stopWith(400, 'bad_count');
    foreach (['fetchedAt','socTimestamp','powerTimestamp','estimateFrom','estimateTo','lastAttempt','measuredSoCTimestamp','chargingEnd'] as $key) if (isset($snap[$key]) && (!is_string($snap[$key]) || strlen($snap[$key]) > 40 || strtotime($snap[$key]) === false)) stopWith(400, 'bad_snapshot_date');
    if (isset($snap['receivedPower']) && !is_bool($snap['receivedPower'])) stopWith(400, 'bad_power_flag');
}
foreach (['appVersion','build'] as $key) if (!is_string($body[$key] ?? null) || !preg_match('/^[0-9.]{1,40}$/D', $body[$key])) stopWith(400, 'bad_version');
if (!is_string($body['createdAt'] ?? null) || strlen($body['createdAt']) > 40 || strtotime($body['createdAt']) === false) stopWith(400, 'bad_created_date');
if (!is_int($body['remainingQuota'] ?? null) || $body['remainingQuota'] < 0 || $body['remainingQuota'] > 50) stopWith(400, 'bad_quota');
if (!is_int($body['backgroundRefreshStatus'] ?? null) || !in_array($body['backgroundRefreshStatus'], [0,1,2], true) || !is_bool($body['lowPowerMode'] ?? null)) stopWith(400, 'bad_runtime_state');
// Optional privacy-filtered MetricKit payload, compatible with older app packets.
if (isset($body['crashDebug'])) {
    $debug = $body['crashDebug'];
    if (!is_array($debug) || array_diff(array_keys($debug), ['breadcrumbs','reports']) || !is_array($debug['breadcrumbs'] ?? null) || count($debug['breadcrumbs']) > 80 || !is_array($debug['reports'] ?? null) || count($debug['reports']) > 1) stopWith(400, 'bad_crash_debug');
    $stages = ['app_launch','app_active','app_background','notification_received','notification_invalid','notification_parsed','route_queued','route_delivering','classification_start','classification_end','open_trip_start','open_trip_end','root_ready','detail_build','detail_appeared','detail_reload_start','detail_reload_end','detail_missing','background_upload_wake'];
    foreach ($debug['breadcrumbs'] as $crumb) {
        if (!is_array($crumb) || array_diff(array_keys($crumb), ['date','stage']) || !in_array($crumb['stage'] ?? '', $stages, true) || !is_string($crumb['date'] ?? null) || strlen($crumb['date']) > 40 || strtotime($crumb['date']) === false) stopWith(400, 'bad_breadcrumb');
    }
    function validMetricTree($tree, int $depth = 0): bool {
        if (!is_array($tree) || $depth > 40) return false;
        $containers = ['crashDiagnostics','hangDiagnostics','cpuExceptionDiagnostics','diskWriteExceptionDiagnostics','diagnosticMetaData','callStackTree','callStacks','callStackRootFrames','subFrames','frames','threads'];
        $numbers = ['address','offsetIntoBinary','sampleCount','threadId','threadAttributed','exceptionType','exceptionCode','signal','cpuArchitecture','cpuSubtype','isCallStackPerThread'];
        foreach ($tree as $key => $value) {
            if (is_int($key)) { if (!validMetricTree($value, $depth + 1)) return false; }
            elseif (in_array($key, $containers, true)) { if (!validMetricTree($value, $depth + 1)) return false; }
            elseif (in_array($key, $numbers, true)) { if (!is_int($value) && !is_float($value) && !is_bool($value)) return false; }
            elseif ($key === 'binaryUUID') { if (!is_string($value) || !preg_match('/^[a-fA-F0-9-]{36}$/D', $value)) return false; }
            elseif (in_array($key, ['appBuildVersion','appVersion','appShortVersion','version'], true)) { if (!is_string($value) || !preg_match('/^[0-9.]{1,40}$/D', $value)) return false; }
            else return false;
        }
        return true;
    }
    foreach ($debug['reports'] as $report) {
        if (!is_array($report) || array_diff(array_keys($report), ['id','receivedAt','diagnosticJSON']) || !is_string($report['id'] ?? null) || !preg_match($uuid, $report['id']) || !is_string($report['receivedAt'] ?? null) || strlen($report['receivedAt']) > 40 || strtotime($report['receivedAt']) === false || !is_string($report['diagnosticJSON'] ?? null) || strlen($report['diagnosticJSON']) > 48000) stopWith(400, 'bad_crash_report');
        if (!validMetricTree(json_decode($report['diagnosticJSON'], true))) stopWith(400, 'bad_metric_tree');
    }
}
$dir = __DIR__ . '/private/packets';
if (!is_dir($dir) && !mkdir($dir, 0700, true) && !is_dir($dir)) stopWith(503, 'storage_unavailable');
$lock = fopen(__DIR__ . '/private/write.lock', 'c');
if (!$lock || !flock($lock, LOCK_EX)) stopWith(503, 'storage_busy');
$file = $dir . '/' . strtolower($id) . '.json';
// Idempotent retries do not generate extra files.
if (is_file($file)) {
    if (!hash_equals(hash_file('sha256', $file), hash('sha256', $raw))) stopWith(409, 'id_conflict');
    header('X-Receipt-ID: ' . $id); stopWith(200, 'already_stored');
}
// Write-only capability with global rate/storage caps; never auto-delete backups or logs.
$counterFile = __DIR__ . '/private/counter.json';
$counter = is_file($counterFile) ? json_decode(file_get_contents($counterFile), true) : [];
$counter = is_array($counter) ? $counter : [];
$minute = gmdate('YmdHi');
if (($counter['minute'] ?? '') !== $minute) { $counter['minute'] = $minute; $counter['requests'] = 0; }
if (($counter['requests'] ?? 0) >= 10) { header('Retry-After: 60'); stopWith(429, 'rate_limited'); }
if (($counter['bytes'] ?? 0) + strlen($raw) > 524288000) stopWith(507, 'storage_limit');
$handle = fopen($file, 'x');
if (!$handle) stopWith(503, 'write_failed');
chmod($file, 0600);
$written = fwrite($handle, $raw); fflush($handle); fclose($handle);
if ($written !== strlen($raw)) stopWith(503, 'write_failed');
$counter['requests'] = ($counter['requests'] ?? 0) + 1;
$counter['bytes'] = ($counter['bytes'] ?? 0) + strlen($raw);
file_put_contents($counterFile, json_encode($counter), LOCK_EX);
flock($lock, LOCK_UN); fclose($lock);
header('X-Receipt-ID: ' . $id);
stopWith(201, 'stored');

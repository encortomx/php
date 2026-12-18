<?php

use Illuminate\Support\Facades\Concurrency;
use Illuminate\Support\Facades\Route;

Route::get('/concurrency', function () {
    // One closure per line: serializable-closure cannot tell two closures on one line apart.
    [$a, $b] = Concurrency::run([
        fn () => 1,
        fn () => 2,
    ]);

    return response()->json(['a' => $a, 'b' => $b]);
});

Route::get('/defer', function () {
    Concurrency::defer([fn () => usleep(100_000)]);

    return response()->noContent();
});

Route::get('/whoami', fn () => response()->json([
    'remote_addr' => $_SERVER['REMOTE_ADDR'] ?? null,
    'compat_var' => $_SERVER['COMPAT_VAR'] ?? null,
]));

// The configured value of each setting, read through the web server: the CLI forces
// some (max_execution_time), and Laravel and Octane change others at runtime.
Route::get('/ini', function () {
    $all = ini_get_all(null, true);

    return response()->json(
        collect(explode(',', (string) request('keys')))
            ->filter()
            ->mapWithKeys(fn (string $key) => [$key => $all[$key]['global_value'] ?? null])
    );
});

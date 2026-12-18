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

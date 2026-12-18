<?php

use Illuminate\Support\Facades\Artisan;
use Illuminate\Support\Facades\Schedule;

Artisan::command('test:ping', function () {
    $this->info('pong');
});

Schedule::command('test:ping')->everyMinute()->appendOutputTo(storage_path('logs/ping.log'));

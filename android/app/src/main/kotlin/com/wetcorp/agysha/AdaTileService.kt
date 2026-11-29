package com.wetcorp.agysha

import android.app.PendingIntent
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/**
 * Плитка «Ада» в шторке быстрых настроек.
 *
 * Плитка не открывает отдельный экран: она поднимает MainActivity с той же
 * меткой `agysha_open_ada_chat`, что и ярлык долгого нажатия, поэтому дальше
 * работает обычный путь captureOpenAdaChat → канал launch → чат Ады.
 *
 * Добавить плитку программно нельзя — Android не даёт приложению положить
 * себя в шторку (requestAddTileService с API 33 только предлагает диалог).
 * Пользователь перетаскивает её сам из «Изменить плитки».
 */
class AdaTileService : TileService() {

    override fun onStartListening() {
        super.onStartListening()
        qsTile?.apply {
            icon = Icon.createWithResource(this@AdaTileService, R.drawable.ic_tile_ada)
            label = getString(R.string.ada_tile_label)
            // Плитка — кнопка-действие, а не переключатель: сразу «выключена».
            state = Tile.STATE_INACTIVE
            updateTile()
        }
    }

    override fun onClick() {
        super.onClick()
        val intent = Intent(this, MainActivity::class.java).apply {
            action = Intent.ACTION_VIEW
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            putExtra(EXTRA_OPEN_ADA_CHAT, true)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            // С Android 14 вариант с Intent объявлен устаревшим.
            val pending = PendingIntent.getActivity(
                this,
                0,
                intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            startActivityAndCollapse(pending)
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(intent)
        }
    }

    private companion object {
        /** Совпадает с extra ярлыка и пузыря Ады (MainActivity.captureOpenAdaChat). */
        const val EXTRA_OPEN_ADA_CHAT = "agysha_open_ada_chat"
    }
}

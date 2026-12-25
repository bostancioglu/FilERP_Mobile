package com.example.rotakod

import android.content.ClipboardManager
import android.content.Context
import android.text.Editable
import android.text.InputType
import android.text.TextWatcher
import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.view.inputmethod.InputMethodManager
import android.widget.EditText
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

internal class TerminalBarcodeInputFactory(
    private val messenger: BinaryMessenger,
) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        TerminalBarcodeInput(context, messenger, viewId, args as? Map<*, *> ?: emptyMap<Any, Any>())

    companion object {
        const val viewType = "filerp/terminal_barcode_input"
    }
}

private class BarcodeEditText(context: Context) : EditText(context) {
    var clipboardOnly = false

    override fun onCheckIsTextEditor(): Boolean = !clipboardOnly && super.onCheckIsTextEditor()

    override fun onCreateInputConnection(outAttrs: EditorInfo): InputConnection? =
        if (clipboardOnly) null else super.onCreateInputConnection(outAttrs)

    override fun dispatchKeyEvent(event: KeyEvent): Boolean {
        if (clipboardOnly && (event.unicodeChar != 0 ||
                event.keyCode == KeyEvent.KEYCODE_ENTER ||
                event.keyCode == KeyEvent.KEYCODE_NUMPAD_ENTER ||
                event.keyCode == KeyEvent.KEYCODE_TAB)) return true
        return super.dispatchKeyEvent(event)
    }

    override fun onTextContextMenuItem(id: Int): Boolean {
        if (clipboardOnly && (id == android.R.id.paste || id == android.R.id.pasteAsPlainText)) {
            return true
        }
        return super.onTextContextMenuItem(id)
    }
}

private class TerminalBarcodeInput(
    context: Context,
    messenger: BinaryMessenger,
    viewId: Int,
    args: Map<*, *>,
) : PlatformView {
    private val channel = MethodChannel(messenger, "${TerminalBarcodeInputFactory.viewType}/$viewId")
    private val field = BarcodeEditText(context)
    private var syncing = false
    private val inputMethod = context.getSystemService(InputMethodManager::class.java)
    private val clipboard = context.getSystemService(ClipboardManager::class.java)
    private var clipboardEnabled = args["clipboardEnabled"] == true
    private var keyboardEnabled = args["keyboardEnabled"] == true
    private var listening = false
    private var listeningSince = 0L
    private var lastClip: Pair<Long, String>? = null
    private val clipboardListener = ClipboardManager.OnPrimaryClipChangedListener { receiveClipboard() }


    init {
        field.apply {
            isSingleLine = true
            showSoftInputOnFocus = keyboardEnabled
            clipboardOnly = clipboardEnabled && !keyboardEnabled
            inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS
            imeOptions = EditorInfo.IME_ACTION_DONE or EditorInfo.IME_FLAG_NO_EXTRACT_UI
            hint = args["hint"] as? String
            contentDescription = hint
            (args["textColor"] as? Number)?.let { setTextColor(it.toInt()) }
            (args["hintColor"] as? Number)?.let { setHintTextColor(it.toInt()) }
            background = null
            setPadding(0, 0, 0, 0)
            setBarcode(args["text"] as? String ?: "")
            addTextChangedListener(object : TextWatcher {
                override fun beforeTextChanged(text: CharSequence?, start: Int, count: Int, after: Int) = Unit

                override fun onTextChanged(text: CharSequence?, start: Int, before: Int, count: Int) {
                    if (!syncing) channel.invokeMethod("changed", text.toString())
                }

                override fun afterTextChanged(text: Editable?) = Unit
            })
            setOnEditorActionListener { _, action, event ->
                when {
                    event != null && isTerminator(event.keyCode) -> handleTerminator(event)
                    event == null && action == EditorInfo.IME_ACTION_DONE -> {
                        submit()
                        true
                    }
                    else -> false
                }
            }
            setOnKeyListener { _, keyCode, event ->
                isTerminator(keyCode) && handleTerminator(event)
            }
            addOnAttachStateChangeListener(object : View.OnAttachStateChangeListener {
                override fun onViewAttachedToWindow(view: View) {
                    updateClipboardListener()
                    view.post {
                        if (view.isAttachedToWindow) {
                            view.requestFocus()
                            if (showSoftInputOnFocus) inputMethod?.showSoftInput(view, InputMethodManager.SHOW_IMPLICIT)
                        }
                    }
                }

                override fun onViewDetachedFromWindow(view: View) = stopClipboardListener()
            })
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "setText" -> {
                    setBarcode(call.arguments as? String ?: "")
                    result.success(null)
                }
                "setKeyboard" -> {
                    keyboardEnabled = call.arguments == true
                    field.showSoftInputOnFocus = keyboardEnabled
                    updateInputMode()
                    if (keyboardEnabled) {
                        field.requestFocus()
                        inputMethod?.showSoftInput(field, InputMethodManager.SHOW_IMPLICIT)
                    } else {
                        inputMethod?.hideSoftInputFromWindow(field.windowToken, 0)
                    }
                    result.success(null)
                }
                "setHint" -> {
                    field.hint = call.arguments as? String
                    field.contentDescription = field.hint
                    result.success(null)
                }
                "setClipboardEnabled" -> {
                    clipboardEnabled = call.arguments == true
                    updateInputMode()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun updateInputMode() {
        val clipboardOnly = clipboardEnabled && !keyboardEnabled
        if (field.clipboardOnly != clipboardOnly) {
            field.clipboardOnly = clipboardOnly
            inputMethod?.restartInput(field)
            if (clipboardOnly && field.isAttachedToWindow) {
                field.requestFocus()
                inputMethod?.hideSoftInputFromWindow(field.windowToken, 0)
            }
        }
        updateClipboardListener()
    }

    private fun updateClipboardListener() {
        if (!field.clipboardOnly || !field.isAttachedToWindow) {
            stopClipboardListener()
        } else if (!listening && clipboard != null) {
            listeningSince = System.currentTimeMillis()
            clipboard.addPrimaryClipChangedListener(clipboardListener)
            listening = true
        }
    }

    private fun stopClipboardListener() {
        if (!listening) return
        clipboard?.removePrimaryClipChangedListener(clipboardListener)
        listening = false
    }

    private fun receiveClipboard() {
        if (!listening || !field.isAttachedToWindow || !field.hasWindowFocus()) return
        val clip = clipboard?.primaryClip ?: return
        val description = clip.description
        if (clip.itemCount != 1 || description.timestamp < listeningSince ||
            description.extras?.getBoolean("android.content.extra.IS_SENSITIVE") == true) return
        val barcode = clip.getItemAt(0).text?.toString()?.trim() ?: return
        val payload = barcode.trim { it.isWhitespace() || it.isISOControl() ||
            it == '\u200b' || it == '\ufeff' }
        if (payload.isEmpty() || barcode.length > 256 ||
            payload.any { it != '\u001d' && (it.isWhitespace() || it.isISOControl()) }) return

        // Android can notify again when it classifies the same clipboard entry.
        val current = description.timestamp to barcode
        if (current == lastClip) return
        lastClip = current
        inputMethod?.hideSoftInputFromWindow(field.windowToken, 0)
        channel.invokeMethod("submit", barcode)
    }

    private fun isTerminator(keyCode: Int): Boolean =
        keyCode == KeyEvent.KEYCODE_ENTER ||
            keyCode == KeyEvent.KEYCODE_NUMPAD_ENTER ||
            keyCode == KeyEvent.KEYCODE_TAB

    private fun handleTerminator(event: KeyEvent): Boolean {
        if (event.keyCode == KeyEvent.KEYCODE_TAB && event.isShiftPressed) return false
        if (event.action == KeyEvent.ACTION_DOWN && event.repeatCount == 0) submit()
        return true
    }

    private fun submit() {
        val barcode = field.text.toString().trim()
        if (barcode.isEmpty()) return
        field.text.clear()
        channel.invokeMethod("submit", barcode)
    }

    private fun setBarcode(text: String) {
        if (field.text.toString() == text) return
        syncing = true
        field.setText(text)
        field.setSelection(field.length())
        syncing = false
    }

    override fun getView(): View = field

    override fun dispose() {
        stopClipboardListener()
        channel.setMethodCallHandler(null)
    }
}

package app.watchlink

import android.os.Bundle
import android.widget.Toast
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.lifecycle.lifecycleScope
import kotlinx.coroutines.launch

/** Asks once whether Onyx may put its watch face on show, then does it. */
class FaceActivity : AppCompatActivity() {
    private val question = registerForActivityResult(ActivityResultContracts.RequestPermission()) { yes ->
        if (yes) show() else { Faces.denied(this); done("Touch and hold the watch face, then swipe to Onyx") }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) question.launch(Faces.PERMISSION)   // answers at once when it was already allowed
    }

    private fun show() { lifecycleScope.launch { done(if (Faces.show(this@FaceActivity)) "Your new watch face is on" else "Touch and hold the watch face, then swipe to Onyx") } }
    private fun done(text: String) { Toast.makeText(this, text, Toast.LENGTH_LONG).show(); finish() }
}

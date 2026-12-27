package com.tendenci.app;

import android.app.Activity;
import android.content.Context;
import android.content.SharedPreferences;

import java.security.KeyStore;

public class CredentialVaultBridge {
    private static final String PREFS_NAME = "ps_vault_prefs";
    private static final String KEY_BIO = "ps_bio_aes_key";
    private static final String KEY_PIN = "ps_pin_aes_key";
    private static final String FIELD_CT = "ct";
    private static final String FIELD_IV = "iv";

    public static boolean hasSavedCredentials(Context ctx)
    {
        SharedPreferences p = ctx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE);
        return p.contains(FIELD_CT) && p.contains(FIELD_IV);
    }

    public static void clear(Context ctx)
    {
        ctx.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE).edit().clear().apply();
        try {
            KeyStore ks = KeyStore.getInstance("AndroidKeyStore");
            ks.load(null);
            if (ks.containsAlias(KEY_BIO)) ks.deleteEntry(KEY_BIO);
            if (ks.containsAlias(KEY_PIN)) ks.deleteEntry(KEY_PIN);
            } catch (Exception ignored)
        {
        }
    }

    public static void startSave(Activity activity, String title, String username, String password)
    {
        BiometricPromptActivity.launch(activity, "save", title, username, password);
    }

    public static void startUnlock(Activity activity, String title)
    {
        BiometricPromptActivity.launch(activity, "unlock", title, null, null);
    }

    public static native void nativeOnSaved(boolean ok);
    public static native void nativeOnUnlocked(String username, String password);
    public static native void nativeOnError(String reason);
}
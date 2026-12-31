package com.tendenci.app;

import android.app.Activity;
import android.content.Intent;
import android.graphics.Color;
import android.graphics.drawable.ColorDrawable;
import android.os.Build;
import android.os.Bundle;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;
import android.view.WindowManager;

import androidx.annotation.NonNull;
import androidx.biometric.BiometricManager;
import androidx.biometric.BiometricPrompt;
import androidx.core.content.ContextCompat;
import androidx.fragment.app.FragmentActivity;

import org.json.JSONObject;

import java.nio.charset.StandardCharsets;
import java.security.KeyStore;
import java.util.concurrent.Executor;

import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

public class BiometricPromptActivity extends FragmentActivity
{
    public static final String EXTRA_MODE = "mode"; // "save" or "unlock"
    public static final String EXTRA_USERNAME = "username";
    public static final String EXTRA_PASSWORD = "password";

    private static final String PREFS_NAME = "ps_vault_prefs";
    private static final String KEY_BIO = "ps_bio_aes_key";
    private static final String KEY_PIN = "ps_pin_aes_key";
    private static final String FIELD_MODE = "mode";
    private static final String FIELD_IV = "iv";
    private static final String FIELD_CT = "ct";

    private static volatile boolean sInFlight = false;

    public static final String EXTRA_PROMPT_TITLE = "prompt_title";

    public static void launch(Activity host, String mode, String title, String username, String password)
    {
        if (host == null || sInFlight) return;
        sInFlight = true;
        Intent intent = new Intent(host, BiometricPromptActivity.class);
        intent.putExtra(EXTRA_MODE, mode);
        intent.putExtra(BiometricPromptActivity.EXTRA_PROMPT_TITLE, title);
        if (username != null) intent.putExtra(EXTRA_USERNAME, username);
        if (password != null) intent.putExtra(EXTRA_PASSWORD, password);
        host.startActivity(intent);
    }

    private String resolvePromptTitle()
    {
        String title = getIntent().getStringExtra(EXTRA_PROMPT_TITLE);
        if (title == null || title.trim().isEmpty())
        {
            return "Sign In";
        }
        return title.trim();
    }

    @Override
    protected void onCreate(Bundle savedInstanceState)
    {
        super.onCreate(savedInstanceState);

        getWindow().setBackgroundDrawable(new ColorDrawable(Color.TRANSPARENT));
        getWindow().clearFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND);

        String mode = getIntent().getStringExtra(EXTRA_MODE);
        if ("save".equals(mode))
        {
            handleSave(
                getIntent().getStringExtra(EXTRA_USERNAME),
                getIntent().getStringExtra(EXTRA_PASSWORD)
            );
            return;
        }
        handleUnlock();
    }

    private void handleSave(String username, String password)
    {
        try
        {
            boolean useBio = isBiometricAvailable();
            if (!useBio)
            {
                SecretKey key = getOrCreateKey(KEY_PIN, false);
                writeEncryptedPayload("pin", key, null, username, password);
                CredentialVaultBridge.nativeOnSaved(true);
                finishAndReset();
                return;
            }

            SecretKey key = getOrCreateKey(KEY_BIO, true);
            Cipher cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.ENCRYPT_MODE, key);

            Executor executor = ContextCompat.getMainExecutor(this);
            BiometricPrompt.PromptInfo info = new BiometricPrompt.PromptInfo.Builder()
                .setTitle(resolvePromptTitle())
                .setSubtitle("Confirm biometrics to save login")
                .setAllowedAuthenticators(
                    Build.VERSION.SDK_INT >= Build.VERSION_CODES.R
                        ? BiometricManager.Authenticators.BIOMETRIC_STRONG
                        : BiometricManager.Authenticators.BIOMETRIC_WEAK)
                .setNegativeButtonText("Skip")
                .build();

            BiometricPrompt prompt = new BiometricPrompt(this, executor,
            new BiometricPrompt.AuthenticationCallback()
            {
                @Override
                public void onAuthenticationError(int errorCode, @NonNull CharSequence errString)
                {
                    CredentialVaultBridge.nativeOnSaved(false);
                    finishAndReset();
                }

                @Override
                public void onAuthenticationSucceeded(@NonNull BiometricPrompt.AuthenticationResult result)
                {
                    try
                    {
                        BiometricPrompt.CryptoObject crypto = result.getCryptoObject();
                        Cipher authedCipher = crypto != null ? crypto.getCipher() : null;
                        writeEncryptedPayload("bio", key, authedCipher, username, password);
                        CredentialVaultBridge.nativeOnSaved(true);
                    }
                    catch (Exception e)
                    {
                        clearVault();
                        CredentialVaultBridge.nativeOnSaved(false);
                    }
                    finally
                    {
                        finishAndReset();
                    }
                }
            });

            prompt.authenticate(info, new BiometricPrompt.CryptoObject(cipher));
        }
        catch (Exception e)
        {
            CredentialVaultBridge.nativeOnSaved(false);
            finishAndReset();
        }
    }

    private void writeEncryptedPayload(
        String modeLabel,
        SecretKey key,
        Cipher existingCipher,
        String username,
        String password
    )
    throws Exception
    {
        Cipher cipher = existingCipher;
        if (cipher == null)
        {
            cipher = Cipher.getInstance("AES/GCM/NoPadding");
            cipher.init(Cipher.ENCRYPT_MODE, key);
        }

        JSONObject payload = new JSONObject();
        payload.put("u", username == null ? "" : username);
        payload.put("p", password == null ? "" : password);

        byte[] ct = cipher.doFinal(payload.toString().getBytes(StandardCharsets.UTF_8));
        getSharedPreferences(PREFS_NAME, MODE_PRIVATE)
            .edit()
            .putString(FIELD_MODE, modeLabel)
            .putString(FIELD_IV, Base64.encodeToString(cipher.getIV(), Base64.NO_WRAP))
            .putString(FIELD_CT, Base64.encodeToString(ct, Base64.NO_WRAP))
            .apply();
    }

    private void handleUnlock()
    {
        var prefs = getSharedPreferences(PREFS_NAME, MODE_PRIVATE);
        String ctB64 = prefs.getString(FIELD_CT, null);
        String ivB64 = prefs.getString(FIELD_IV, null);
        String storedMode = prefs.getString(FIELD_MODE, "bio");

        if (ctB64 == null || ivB64 == null)
        {
            finishWithError("No saved credentials");
            return;
        }

        boolean bioAvailable = isBiometricAvailable();
        if ("bio".equals(storedMode) && !bioAvailable)
        {
            clearVault();
            finishWithError("Biometrics unavailable; sign in normally.");
            return;
        }

        final int allowedAuth;
        final String alias;
        final String subtitle;
        if (bioAvailable)
        {
            allowedAuth = (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R)
                ? BiometricManager.Authenticators.BIOMETRIC_STRONG
                : BiometricManager.Authenticators.BIOMETRIC_WEAK;
            alias = KEY_BIO;
            subtitle = "Confirm biometrics to sign in";
        }
        else
        {
            allowedAuth = (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R)
                ? BiometricManager.Authenticators.DEVICE_CREDENTIAL
                : BiometricManager.Authenticators.BIOMETRIC_WEAK;
            alias = KEY_PIN;
            subtitle = "Enter device PIN to sign in";
        }

        Executor executor = ContextCompat.getMainExecutor(this);
        BiometricPrompt.PromptInfo.Builder promptBuilder = new BiometricPrompt.PromptInfo.Builder()
            .setTitle(resolvePromptTitle())
            .setSubtitle(subtitle)
            .setAllowedAuthenticators(allowedAuth);

        if (bioAvailable)
        {
            promptBuilder.setNegativeButtonText("Use password");
        }

        Cipher decryptCipher = null;
        BiometricPrompt.CryptoObject cryptoObject = null;
        if (bioAvailable)
        {
            try
            {
                SecretKey key = getOrCreateKey(KEY_BIO, true);
                byte[] iv = Base64.decode(ivB64, Base64.NO_WRAP);
                decryptCipher = Cipher.getInstance("AES/GCM/NoPadding");
                decryptCipher.init(Cipher.DECRYPT_MODE, key, new GCMParameterSpec(128, iv));
                cryptoObject = new BiometricPrompt.CryptoObject(decryptCipher);
            }
            catch (android.security.keystore.KeyPermanentlyInvalidatedException e)
            {
                clearVault();
                finishWithError("Biometrics changed; sign in normally.");
                return;
            }
            catch (Exception e)
            {
                clearVault();
                finishWithError("Could not prepare unlock.");
                return;
            }
        }

        final Cipher finalDecryptCipher = decryptCipher;
        final byte[] finalCt = Base64.decode(ctB64, Base64.NO_WRAP);
        final boolean finalBioAvailable = bioAvailable;
        final String finalAlias = alias;

        BiometricPrompt prompt = new BiometricPrompt(this, executor, new BiometricPrompt.AuthenticationCallback()
        {
            @Override
            public void onAuthenticationError(int errorCode, @NonNull CharSequence errString)
            {
                finishWithError(errString.toString());
            }

            @Override
            public void onAuthenticationSucceeded(@NonNull BiometricPrompt.AuthenticationResult result)
            {
                try
                {
                    Cipher cipher = finalDecryptCipher;
                    if (finalBioAvailable)
                    {
                        BiometricPrompt.CryptoObject resCrypto = result.getCryptoObject();
                        cipher = (resCrypto != null) ? resCrypto.getCipher() : null;
                    }
                    else
                    {
                        SecretKey pinKey = getOrCreateKey(finalAlias, false);
                        byte[] iv = Base64.decode(ivB64, Base64.NO_WRAP);
                        cipher = Cipher.getInstance("AES/GCM/NoPadding");
                        cipher.init(Cipher.DECRYPT_MODE, pinKey, new GCMParameterSpec(128, iv));
                    }

                    if (cipher == null)
                    {
                        throw new IllegalStateException("Missing authenticated cipher");
                    }

                    byte[] plain = cipher.doFinal(finalCt);
                    JSONObject obj = new JSONObject(new String(plain, StandardCharsets.UTF_8));
                    CredentialVaultBridge.nativeOnUnlocked(
                        obj.optString("u", ""),
                        obj.optString("p", "")
                    );
                }
                catch (Exception e)
                {
                    clearVault();
                    CredentialVaultBridge.nativeOnError("Stored credentials invalidated.");
                }
                finally
                {
                    finishAndReset();
                }
            }
        });

        if (cryptoObject != null)
        {
            prompt.authenticate(promptBuilder.build(), cryptoObject);
        } else {
            prompt.authenticate(promptBuilder.build());
        }
    }

    private boolean isBiometricAvailable()
    {
        BiometricManager bm = BiometricManager.from(this);
        int auth = (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R)
            ? BiometricManager.Authenticators.BIOMETRIC_STRONG
            : BiometricManager.Authenticators.BIOMETRIC_WEAK;
        return bm.canAuthenticate(auth) == BiometricManager.BIOMETRIC_SUCCESS;
    }

    private SecretKey getOrCreateKey(String alias, boolean biometricBound) throws Exception
    {
        KeyStore ks = KeyStore.getInstance("AndroidKeyStore");
        ks.load(null);
        if (ks.containsAlias(alias))
        {
            return (SecretKey) ks.getKey(alias, null);
        }

        KeyGenParameterSpec.Builder builder = new KeyGenParameterSpec.Builder(
            alias,
            KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setRandomizedEncryptionRequired(true);

            if (biometricBound && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N)
            {
            builder.setUserAuthenticationRequired(true);
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R)
            {
                builder.setInvalidatedByBiometricEnrollment(true);
            }
        }

        KeyGenerator kg = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore");
        kg.init(builder.build());
        return kg.generateKey();
    }

    private void clearVault()
    {
            getSharedPreferences(PREFS_NAME, MODE_PRIVATE).edit().clear().apply();
            try {
                KeyStore ks = KeyStore.getInstance("AndroidKeyStore");
                ks.load(null);
                if (ks.containsAlias(KEY_BIO)) ks.deleteEntry(KEY_BIO);
                if (ks.containsAlias(KEY_PIN)) ks.deleteEntry(KEY_PIN);
                } catch (Exception ignored)
            {
            }
        }

    private void finishWithError(String reason)
    {
        CredentialVaultBridge.nativeOnError(reason);
        finishAndReset();
    }

    @SuppressWarnings("deprecation")
    private void finishAndReset()
    {
        sInFlight = false;
        finish();
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE)
        {
            overrideActivityTransition(OVERRIDE_TRANSITION_CLOSE, 0, 0);
        }
        else
        {
            overridePendingTransition(0, 0);
        }
    }
}
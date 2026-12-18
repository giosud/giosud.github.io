// Chiede al browser di salvare l'accesso nel suo gestore password (l'app non conserva la password).
export async function store(id, password) {
    if (window.PasswordCredential && navigator.credentials)
        await navigator.credentials.store(new PasswordCredential({ id, password, name: id }));
}

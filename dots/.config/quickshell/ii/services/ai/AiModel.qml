import QtQuick;

/**
 * An AI model representation.
 * - name: Friendly name of the model
 * - icon: Icon name of the model
 * - description: Description of the model
 * - endpoint: Endpoint of the model
 * - model: Model code (like gpt-4.1 or gemini-2.5-flash)
 * - requires_key: Whether the model requires an API key
 * - key_id: The identifier of the API key. Use the same identifier for models that can be accessed with the same key.
 * - key_get_link: Link to get an API key
 * - key_get_description: Description of pricing and how to get an API key
 * - api_format: The API format of the model. Can be "openai", "mistral", "gemini" (generateContent, legacy) or
 *   "gemini-interactions" (Interactions API, caelestia4). Default is "openai".
 * - extraParams: Extra parameters to be passed to the model. This is a JSON object.
 * - is_ollama, capabilities (caelestia4): set for the local Ollama models; capabilities is what the server lists for
 *   the model (e.g. "tools"), or null when it doesn't say
 * - cloud (caelestia4): the local Ollama server passes this model's requests on to another machine
 */

QtObject {
    property string name
    property string icon
    property string description
    property string homepage
    property string endpoint
    property string model
    property bool requires_key: true
    property string key_id
    property string key_get_link
    property string key_get_description
    property string api_format: "openai"
    property var tools
    property var extraParams: ({})
    property bool is_ollama: false
    property var capabilities: null
    property bool cloud: false
}

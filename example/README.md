# Flutter Fixtures Example

This example demonstrates how to use the Flutter Fixtures library to mock HTTP requests in a Flutter application.

## Hive Community Edition

From `example/`, run `flutter run -t lib/hive_ce_example.dart`. The standalone
[Saved walks page](lib/hive_ce_example.dart) uses the same repository for
[fixture assets](assets/fixtures/hive_ce), a real Hive CE memory box and replay.
The box and recordings last for this run.

1. In **Fixtures**, start recording, tap **Read favorite**, choose **Forest** and tap **Select**.
2. Tap **Add Coastal trail**. The fixture returns key 8. Stop recording and save the session.
3. Switch to **Hive CE**, open **Recorded sessions** and select the session.
4. Repeat the read and add. Replay supplies the favorite and key 8 without opening a picker or changing the box.
5. Stop replay and tap **List walks**. The box is empty. Tap **Add Coastal trail** again, then **List walks**, to see the first real entry.

The example rejects unmatched calls during replay. **Forget selection** clears
any choices saved with **Remember**. Run `flutter test test/hive_ce_example_test.dart`
to exercise the page and an offline session shared with Dio and sqflite.

## Getting Started

1. Run the example app:
   ```
   flutter run
   ```

2. The app will show a basic example of using Flutter Fixtures with Dio.

3. You can select different selector types:
   - **Random**: Randomly selects a fixture response
   - **Default**: Always selects the fixture marked as default
   - **Pick**: Shows a dialog for the user to pick the response

4. Click the "Make Request" button to make a mock HTTP request.

## How It Works

The example app uses the Flutter Fixtures library to intercept HTTP requests made with Dio and return mock responses from fixture files.

### Fixture Files

The fixture files are located in the `assets/fixtures` directory:

- `POST_login.json`: Contains mock responses for the login endpoint
- `data/POST_login_success.json`: Contains the data for a successful login response

## Customizing the Example

You can customize the example by:

1. Adding more fixture files in the `assets/fixtures` directory
2. Modifying the existing fixture files
3. Changing the request parameters in the code

## Learn More

For more information about the Flutter Fixtures library, see the main README.

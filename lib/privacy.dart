import 'package:flutter/material.dart';

import 'api_config.dart';

class PrivacyNotice extends StatelessWidget {
  const PrivacyNotice({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Privacy and location')),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Trip support messages and replies are stored with the trip for authorised staff to resolve issues. Never include passwords, ID numbers or verification codes.',
        ),
        const SizedBox(height: 16),
        const Text(
          'Account and trips',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const Text(
          'We use your mobile number for verification, profile details for your account and trip records for booking and fares. Eligible drivers can see requested pickup and destination addresses regardless of distance.',
        ),
        const Divider(height: 32),
        const Text(
          'Driver location',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const Text(
          'While online, AMAN DRIVE sends precise driver location even in the background or when the screen is locked. The assigned customer sees the latest location, driver name and vehicle during an accepted or ongoing trip. Go offline to stop updates.',
        ),
        const Divider(height: 32),
        const Text(
          'Documents and services',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const Text(
          'Authorized reviewers check driver identity, licence, photos and vehicle documents. SMS, hosting, mapping and routing providers process the information needed for their services.',
        ),
        const Divider(height: 32),
        const Text(
          'Your choices',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const Text(
          'Edit your profile, manage Android permissions or request account deletion from the account menu. Deletion covers both roles. Anonymized trip and financial records may remain.',
        ),
        const SizedBox(height: 16),
        SelectableText(
          '${ApiConfig.apiBaseUrl}/privacy\n${ApiConfig.apiBaseUrl}/account-deletion',
        ),
      ],
    ),
  );
}

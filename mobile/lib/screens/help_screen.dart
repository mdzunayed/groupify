import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../widgets/common.dart';

/// One Help topic: its icon, its question and the answer's paragraphs.
typedef HelpTopic = ({IconData icon, String title, List<String> answer});

/// What Help says. Every answer describes what this build of the app really does, including what is not there yet.
const helpTopics = <HelpTopic>[
  (icon: Icons.groups_outlined, title: 'Start a community', answer: [
    'In Groups, tap + and name your community. You lead it: you can plan rides, write its description and start and end its rides.',
    'To let other riders find it, open the community, tap the menu and choose Make public. Any rider can then join it '
        'from Discover as a Member. Make private stops new riders joining; everyone already in it stays.',
    'To invite riders, even to a private community, tap the menu and choose Invite riders. Share or copy the code; anyone '
        'who enters it joins as a Member for the next 7 days. Leaders and Co-leaders can invite, and a Leader removes a '
        'Co-leader or Member from the Members tab (a Co-leader removes Members).',
  ]),
  (icon: Icons.travel_explore, title: 'Find a community', answer: [
    'In Groups, open Discover to see the public communities you are not in yet, and search them by name.',
    'Joining makes you a Member. Its members see your name and picture, and you see its rides, announcements and members. '
        'Got an invite code? Tap the key at the top of Groups and enter it.',
    'To leave, open the community, tap the menu and choose Leave community. You leave its live rides too. A Leader cannot '
        'leave yet, and a rider with an open SOS can leave once it is resolved.',
  ]),
  (icon: Icons.pedal_bike, title: 'Plan a ride', answer: [
    'Leaders and Co-leaders plan rides from Create Ride on Home, or from a community. Give it a title, a ride type and a '
        'time, or start it when the group is ready.',
    'Set the route on the map: a destination and any breakpoints on the way. You can save a route and plan later rides on '
        'it from Saved Routes.',
  ]),
  (icon: Icons.event_available_outlined, title: 'Go on a ride', answer: [
    'Open a planned ride and tap "I\'m going" so your leaders know you are coming. It shares nothing else.',
    'When a Leader or Co-leader starts the ride, open it and join. Only the riders who joined are on the live ride.',
  ]),
  (icon: Icons.my_location, title: 'Location on a live ride', answer: [
    'Your location is shared only after you tap Share on the live ride, only with the riders on that ride, and only '
        'while the live ride screen is open. Leaving the screen stops it.',
    'Without a connection, sharing pauses and the points wait on your phone until they can be sent. Distances on Profile '
        'count only the rides where you shared your location.',
  ]),
  (icon: Icons.warning_amber_rounded, title: 'SOS', answer: [
    'On a live ride, SOS asks first and then alerts the riders on that ride when Groupify is open on their phone. If you '
        'share your location, your last shared point is attached.',
    'When you no longer need help, open the SOS and tap "I\'m safe · Cancel SOS". A Leader or Co-leader can also resolve it.',
    'SOS is not a call to emergency services. For urgent help, call your local emergency number (999 in Bangladesh).',
  ]),
  (icon: Icons.sensors, title: 'Push-to-talk', answer: [
    'Push-to-talk shows who has the floor on a live ride: tap to talk and tap again to stop. Leaders and Co-leaders can take '
        'the floor from a Member.',
    'It does not carry voice yet. Use ride chat to send messages to the riders on the ride.',
  ]),
  (icon: Icons.person_outline, title: 'Your profile and privacy', answer: [
    'Riders in your communities see your name and picture. Change them, and your riding type, in Settings.',
    'Where your server offers it, Settings also lets you deactivate your account or ask for it to be deleted.',
  ]),
];

/// Help & Support, from Profile (design 13).
class HelpScreen extends StatelessWidget {
  const HelpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(body: PageBody(children: [
      ScreenTitle('Help & Support', onBack: () => Navigator.of(context).maybePop()),
      const Text('How Groupify works, and what it does with your location and SOS.', style: AppText.muted),
      Column(children: [for (final topic in helpTopics) _Topic(topic: topic)]),
    ]));
  }
}

class _Topic extends StatelessWidget {
  const _Topic({required this.topic});
  final HelpTopic topic;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: AppColors.border))),
      child: Theme(data: Theme.of(context).copyWith(dividerColor: Colors.transparent), child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(left: 40, bottom: Space.lg),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        iconColor: AppColors.brand,
        collapsedIconColor: AppColors.iconMuted,
        leading: Icon(topic.icon, color: AppColors.text),
        title: Text(topic.title, style: AppText.label.copyWith(fontSize: 17, fontWeight: FontWeight.w600)),
        children: [
          for (final (i, paragraph) in topic.answer.indexed)
            Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : Space.sm), child: Text(paragraph, style: AppText.body.copyWith(fontSize: 15))),
        ],
      )),
    );
  }
}
